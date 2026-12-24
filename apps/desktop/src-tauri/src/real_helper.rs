//! The real `cc-helper` on a sound file, into the host's state. Left out of the
//! usual run: it needs the built helper, the medium speech model and Apple's
//! English to Traditional Chinese language pack. Run with
//! `bun run test:helper`. It is only ever given a file, so it hears nothing.

use crate::captions::{Captions, Message, Phase, TranslatorState};
use crate::helper::{Command, Output, Sink, Supervisor};
use crate::host::Host;
use crate::settings::SpeechModel;
use crate::settings::tests::TempDir;
use crate::shortcuts::tests::Fake;
use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::mpsc::{self, Receiver};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const HELPER: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/binaries/cc-helper-aarch64-apple-darwin"
);

/// Writes `words` as speech in a WAV file. `say -o` plays nothing.
fn say(dir: &Path, words: &str) -> PathBuf {
    let path = dir.join("speech.wav");
    let said = std::process::Command::new("/usr/bin/say")
        .args(["-v", "Samantha", "--data-format=LEI16@16000", "-o"])
        .args([path.as_os_str(), words.as_ref()])
        .status()
        .unwrap();
    assert!(said.success());
    path
}

/// A host whose helper captions `file`.
fn captioning(file: PathBuf, dir: &TempDir) -> (Host<Fake>, Supervisor, Receiver<(u64, Output)>) {
    let (send, receive) = mpsc::channel();
    let send = Mutex::new(send);
    let sink: Sink = Arc::new(move |run, output| {
        let _ = send.lock().unwrap().send((run, output));
    });
    let supervisor = Supervisor::new(
        move |wanted| Command {
            program: HELPER.into(),
            args: vec![
                "--file".into(),
                file.to_str().unwrap().into(),
                "--model".into(),
                wanted.model.name().into(),
                "--translate-to".into(),
                wanted.translate_to.code().into(),
            ],
        },
        sink,
    );
    let host = Host::start(dir.0.clone(), Fake::default(), Vec::new());
    (host, supervisor, receive)
}

#[test]
#[ignore = "runs the real helper"]
fn english_and_chinese_reach_the_hosts_state() {
    let dir = TempDir::new();
    let file = say(
        &dir.0,
        "The lighthouse keeper painted seven purple bicycles yesterday afternoon. \
         [[slnc 2000]] We should leave before the storm reaches the valley.",
    );
    let (mut host, mut supervisor, output) = captioning(file, &dir);
    let wanted = host.wanted();
    assert_eq!(wanted, Some(SpeechModel::Medium.into()));
    supervisor.want(wanted, host.captions_mut());
    loop {
        match output.recv_timeout(Duration::from_secs(120)).unwrap() {
            (run, Output::Message(message)) => {
                host.captions_mut().receive(run, message);
            }
            (run, Output::Ended) => {
                supervisor.ended(run);
                host.captions_mut().ended(run);
                break;
            }
        }
    }
    supervisor.shut_down();

    let lines = host.captions().lines();
    for line in &lines {
        println!(
            "EN {}\nZH {}",
            line.text,
            line.translation.as_deref().unwrap_or("-")
        );
    }
    let status = host.snapshot().captions;
    assert_eq!(status.phase, Phase::Ended, "{status:?}");
    assert_eq!(
        status.translator,
        Some(TranslatorState::Ready),
        "{status:?}"
    );
    assert!(!status.silent);
    let english: String = lines.iter().map(|line| line.text.to_lowercase()).collect();
    for word in ["lighthouse", "bicycles", "valley"] {
        assert!(english.contains(word), "{english}");
    }
    assert!(lines.len() >= 2);
    for line in &lines {
        let chinese = line.translation.as_deref().unwrap_or_default();
        assert!(line.is_final, "{line:?}");
        assert!(
            chinese
                .chars()
                .any(|c| ('\u{4e00}'..='\u{9fff}').contains(&c)),
            "{line:?}"
        );
    }
}

fn alive(pid: u32) -> bool {
    std::process::Command::new("/bin/kill")
        .args(["-0", &pid.to_string()])
        .stderr(Stdio::null())
        .status()
        .unwrap()
        .success()
}

/// Stands in for the app: starts the helper holding its stdin, passes on what it
/// says, and is then killed outright.
const PARENT: &str = r#"
import subprocess, sys
p = subprocess.Popen(sys.argv[1:], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
print(p.pid, flush=True)
for line in p.stdout:
    sys.stdout.buffer.write(line)
    sys.stdout.flush()
"#;

/// Kills the stand-in app once the helper has said `until`, and waits for the
/// helper to go.
fn kill_the_app_when(until: &str) {
    let dir = TempDir::new();
    let file = say(
        &dir.0,
        &"This sentence is here to take some time. ".repeat(12),
    );
    let mut parent = std::process::Command::new("/usr/bin/python3")
        .args(["-I", "-c", PARENT, HELPER, "--model", "medium", "--file"])
        .arg(&file)
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut lines = BufReader::new(parent.stdout.take().unwrap()).lines();
    let pid: u32 = lines.next().unwrap().unwrap().parse().unwrap();
    lines
        .find(|line| line.as_ref().is_ok_and(|line| line.contains(until)))
        .unwrap()
        .unwrap();
    assert!(alive(pid));
    parent.kill().unwrap();
    parent.wait().unwrap();

    let deadline = Instant::now() + Duration::from_secs(6);
    while alive(pid) && Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(50));
    }
    let left = alive(pid);
    if left {
        // Ours, from above. Don't leave it running.
        let _ = std::process::Command::new("/bin/kill")
            .args(["-9", &pid.to_string()])
            .status();
    }
    std::io::stdout().flush().unwrap();
    assert!(!left, "the helper outlived the app");
}

#[test]
#[ignore = "runs the real helper"]
fn no_helper_is_left_when_the_app_is_killed_while_captioning() {
    kill_the_app_when(r#""event":"caption""#);
}

#[test]
#[ignore = "runs the real helper"]
fn no_helper_is_left_when_the_app_is_killed_while_loading() {
    kill_the_app_when("loading");
}

/// Something else ending the helper is not the audio running out.
#[test]
#[ignore = "runs the real helper"]
fn a_helper_ended_by_a_signal_is_a_failure() {
    let dir = TempDir::new();
    let file = say(
        &dir.0,
        &"This sentence is here to take some time. ".repeat(12),
    );
    for signal in ["-TERM", "-INT", "-HUP"] {
        let mut helper = std::process::Command::new(HELPER)
            .args(["--model", "medium", "--file"])
            .arg(&file)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        let pid = helper.id().to_string();
        let mut captions = Captions::default();
        let run = captions.begin();
        let mut signalled = false;
        for line in BufReader::new(helper.stdout.take().unwrap()).lines() {
            let message: Message = serde_json::from_str(&line.unwrap()).unwrap();
            let captioning = matches!(message, Message::Caption { .. });
            captions.receive(run, message);
            if captioning && !signalled {
                signalled = true;
                let sent = std::process::Command::new("/bin/kill")
                    .args([signal, &pid])
                    .status()
                    .unwrap();
                assert!(sent.success());
            }
        }
        helper.wait().unwrap();
        assert!(signalled);
        captions.ended(run);
        assert_eq!(captions.status().phase, Phase::Failed, "{signal}");
        assert!(captions.status().problem.is_some());
        assert!(captions.lines().iter().all(|line| line.is_final));
    }
}
