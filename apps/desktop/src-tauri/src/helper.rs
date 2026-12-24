//! Runs the speech helper (`cc-helper`) and keeps it matched to what is wanted.
//!
//! The app holds the helper's stdin. The helper stops when that closes, which
//! it does however this process ends, so none is left behind.

use crate::captions::{Captions, Message};
use crate::i18n::{Key, Text};
use crate::settings::{CaptionStyle, NativeLanguage, SpeechModel, SpokenLanguage};
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, Stdio};
use std::sync::Arc;
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

/// How long a helper gets to stop by itself before it is killed.
const PATIENCE: Duration = Duration::from_secs(2);

/// How to start a helper.
pub struct Command {
    pub program: PathBuf,
    pub args: Vec<String>,
}

#[derive(Debug, PartialEq)]
pub enum Output {
    Message(Message),
    /// The helper has closed its output, so nothing more will come.
    Ended,
}

/// Told what each run of the helper says, from that run's own thread.
pub type Sink = Arc<dyn Fn(u64, Output) + Send + Sync>;

struct Process {
    child: Child,
    stdin: Option<ChildStdin>,
}

impl Process {
    fn start(command: &Command, run: u64, sink: Sink) -> std::io::Result<Process> {
        // Stderr is left as ours: it is the helper's log.
        let mut child = std::process::Command::new(&command.program)
            .args(&command.args)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        let stdin = child.stdin.take();
        let stdout = child.stdout.take().expect("stdout was piped");
        thread::Builder::new()
            .name("captions".into())
            .spawn(move || read(BufReader::new(stdout), run, &*sink))?;
        Ok(Process { child, stdin })
    }

    /// Closes its input and, on another thread, waits for it to go.
    fn stop(mut self, patience: Duration) -> JoinHandle<()> {
        drop(self.stdin.take());
        thread::spawn(move || {
            let deadline = Instant::now() + patience;
            while matches!(self.child.try_wait(), Ok(None)) {
                if Instant::now() >= deadline {
                    eprintln!("[helper] it didn't stop, so it is being killed");
                    if let Err(e) = self.child.kill() {
                        eprintln!("[helper] couldn't kill it: {e}");
                    }
                    break;
                }
                thread::sleep(Duration::from_millis(10));
            }
            if let Err(e) = self.child.wait() {
                eprintln!("[helper] couldn't wait for it: {e}");
            }
        })
    }
}

fn read(mut output: impl BufRead, run: u64, sink: &(dyn Fn(u64, Output) + Send + Sync)) {
    let mut line = Vec::new();
    loop {
        line.clear();
        match output.read_until(b'\n', &mut line) {
            Ok(0) => break,
            Ok(_) => match serde_json::from_slice(&line) {
                Ok(message) => sink(run, Output::Message(message)),
                // Whatever else a library may print is not ours to choke on. Its
                // text is left out of the log, since it may hold captions.
                Err(e) => eprintln!("[helper] skipped a line that isn't a message: {e}"),
            },
            Err(e) => {
                eprintln!("[helper] couldn't read: {e}");
                break;
            }
        }
    }
    sink(run, Output::Ended);
}

/// What a run of the helper is started with. A change to any of it restarts it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Wanted {
    pub model: SpeechModel,
    pub language: SpokenLanguage,
    pub translate_to: NativeLanguage,
    pub style: CaptionStyle,
}

impl From<SpeechModel> for Wanted {
    fn from(model: SpeechModel) -> Wanted {
        Wanted {
            model,
            language: SpokenLanguage::default(),
            translate_to: NativeLanguage::default(),
            style: CaptionStyle::default(),
        }
    }
}

pub struct Supervisor {
    command: Box<dyn Fn(Wanted) -> Command + Send>,
    sink: Sink,
    patience: Duration,
    /// What was last asked for. It stays when a helper dies, so that one is
    /// started again only when asked afresh, never in a loop.
    wanted: Option<Wanted>,
    process: Option<(u64, Process)>,
    stopping: Vec<JoinHandle<()>>,
}

impl Supervisor {
    pub fn new(command: impl Fn(Wanted) -> Command + Send + 'static, sink: Sink) -> Self {
        Supervisor {
            command: Box::new(command),
            sink,
            patience: PATIENCE,
            wanted: None,
            process: None,
            stopping: Vec::new(),
        }
    }

    /// Starts, stops or swaps the helper if what is wanted has changed.
    pub fn want(&mut self, wanted: Option<Wanted>, captions: &mut Captions) {
        if wanted == self.wanted {
            return;
        }
        self.wanted = wanted;
        self.stop();
        let Some(wanted) = wanted else {
            captions.off();
            return;
        };
        let run = captions.begin();
        captions.speaking(run, wanted.language, wanted.translate_to);
        match Process::start(&(self.command)(wanted), run, self.sink.clone()) {
            Ok(process) => self.process = Some((run, process)),
            Err(e) => {
                eprintln!("[helper] couldn't start: {e}");
                captions
                    .failed_to_start(Text::from(Key::HelperNotStarted).with("error", Text::raw(e)));
            }
        }
    }

    /// The helper of `run` has ended by itself.
    pub fn ended(&mut self, run: u64) {
        if self.process.as_ref().is_some_and(|(of, _)| *of == run) {
            self.stop();
        }
    }

    fn stop(&mut self) {
        self.stopping.retain(|reaper| !reaper.is_finished());
        if let Some((_, process)) = self.process.take() {
            self.stopping.push(process.stop(self.patience));
        }
    }

    /// Stops the helper and returns once every one has gone. For quitting.
    pub fn shut_down(&mut self) {
        self.wanted = None;
        self.stop();
        for reaper in self.stopping.drain(..) {
            if reaper.join().is_err() {
                eprintln!("[helper] the thread stopping it panicked");
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::captions::Phase;
    use crate::i18n::Language;
    use std::sync::Mutex;
    use std::sync::mpsc::{self, Receiver};

    /// A shell script standing in for the helper. Nothing here can hear anything.
    fn fake(script: &'static str) -> impl Fn(Wanted) -> Command + Send + 'static {
        move |wanted| Command {
            program: "/bin/sh".into(),
            args: vec![
                "-c".into(),
                script.into(),
                "fake".into(),
                format!("{:?}", wanted.model),
            ],
        }
    }

    fn supervisor(script: &'static str) -> (Supervisor, Receiver<(u64, Output)>) {
        let (send, receive) = mpsc::channel();
        let send = Mutex::new(send);
        let sink: Sink = Arc::new(move |run, output| {
            // The test may have stopped listening.
            let _ = send.lock().unwrap().send((run, output));
        });
        (Supervisor::new(fake(script), sink), receive)
    }

    fn next(output: &Receiver<(u64, Output)>) -> (u64, Output) {
        output.recv_timeout(Duration::from_secs(10)).unwrap()
    }

    /// Applies what arrives, as the app does, until the run has ended.
    fn run_to_end(
        supervisor: &mut Supervisor,
        output: &Receiver<(u64, Output)>,
        captions: &mut Captions,
    ) {
        loop {
            match next(output) {
                (run, Output::Message(message)) => {
                    captions.receive(run, message);
                }
                (run, Output::Ended) => {
                    supervisor.ended(run);
                    captions.ended(run);
                    return;
                }
            }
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

    /// Says its process ID as a caption, so a test can watch for it.
    const WAITS: &str = r#"printf '{"event":"caption","id":"pid","text":"%s","final":false,"lag":0}\n' $$
        printf '{"event":"caption","id":"model","text":"%s","final":true,"lag":0}\n' "$1"
        cat >/dev/null"#;

    fn pid_and_model(output: &Receiver<(u64, Output)>) -> (u32, String) {
        let text = || match next(output) {
            (_, Output::Message(Message::Caption { text, .. })) => text,
            other => panic!("{other:?}"),
        };
        (text().parse().unwrap(), text())
    }

    #[test]
    fn what_the_helper_says_reaches_the_captions() {
        let (mut supervisor, output) = supervisor(
            r#"echo '{"event":"status","state":"listening"}'
               echo 'some library chatting'
               printf '\377\n'
               echo '{"event":"caption","id":"1","text":"Hello.","final":true,"lag":0.1}'
               echo '{"event":"translation","id":"1","text":"哈囉。"}'
               echo '{"event":"status","state":"ended"}'"#,
        );
        let mut captions = Captions::default();
        supervisor.want(Some(SpeechModel::Medium.into()), &mut captions);
        run_to_end(&mut supervisor, &output, &mut captions);
        let lines = captions.lines();
        assert_eq!(lines.len(), 1);
        assert_eq!(lines[0].text, "Hello.");
        assert_eq!(lines[0].translation.as_deref(), Some("哈囉。"));
        assert_eq!(captions.status().phase, Phase::Ended);
    }

    #[test]
    fn stopping_closes_the_helpers_input_and_it_goes() {
        let (mut supervisor, output) = supervisor(WAITS);
        // Far longer than `next` waits, so that only its input closing can end it in time.
        supervisor.patience = Duration::from_secs(60);
        let mut captions = Captions::default();
        supervisor.want(Some(SpeechModel::Medium.into()), &mut captions);
        let (pid, model) = pid_and_model(&output);
        assert_eq!(model, "Medium");
        assert!(alive(pid));
        // Asking for the same again changes nothing.
        supervisor.want(Some(SpeechModel::Medium.into()), &mut captions);
        assert!(alive(pid));
        supervisor.want(None, &mut captions);
        assert_eq!(next(&output), (1, Output::Ended));
        assert_eq!(captions.status().phase, Phase::Off);
        supervisor.shut_down();
        assert!(!alive(pid));
    }

    #[test]
    fn another_model_means_another_helper() {
        let (mut supervisor, output) = supervisor(WAITS);
        let mut captions = Captions::default();
        supervisor.want(Some(SpeechModel::Medium.into()), &mut captions);
        let (first, _) = pid_and_model(&output);
        supervisor.want(Some(SpeechModel::Small.into()), &mut captions);
        let mut seen = Vec::new();
        while seen.len() < 3 {
            seen.push(next(&output));
        }
        assert!(seen.contains(&(1, Output::Ended)));
        assert!(seen.iter().any(|(run, output)| *run == 2
            && matches!(output, Output::Message(Message::Caption { text, .. }) if text == "Small")));
        supervisor.shut_down();
        assert!(!alive(first));
    }

    #[test]
    fn quitting_kills_a_helper_that_will_not_stop() {
        let (mut supervisor, output) = supervisor(
            r#"printf '{"event":"caption","id":"pid","text":"%s","final":false,"lag":0}\n' $$
               printf '{"event":"caption","id":"model","text":"x","final":true,"lag":0}\n'
               exec sleep 30"#,
        );
        supervisor.patience = Duration::from_millis(200);
        let mut captions = Captions::default();
        supervisor.want(Some(SpeechModel::Medium.into()), &mut captions);
        let (pid, _) = pid_and_model(&output);
        let began = Instant::now();
        supervisor.shut_down();
        assert!(began.elapsed() < Duration::from_secs(5));
        assert!(!alive(pid));
    }

    #[test]
    fn a_helper_that_dies_is_not_started_again_until_asked() {
        let (mut supervisor, output) = supervisor("exit 1");
        let mut captions = Captions::default();
        supervisor.want(Some(SpeechModel::Medium.into()), &mut captions);
        run_to_end(&mut supervisor, &output, &mut captions);
        assert_eq!(captions.status().phase, Phase::Failed);
        supervisor.want(Some(SpeechModel::Medium.into()), &mut captions);
        assert!(output.recv_timeout(Duration::from_millis(200)).is_err());
        // Stop and start is asking afresh.
        supervisor.want(None, &mut captions);
        supervisor.want(Some(SpeechModel::Medium.into()), &mut captions);
        assert_eq!(next(&output).1, Output::Ended);
    }

    #[test]
    fn a_helper_that_is_missing_is_reported() {
        let mut supervisor = Supervisor::new(
            |_| Command {
                program: "/nonexistent/cc-helper".into(),
                args: Vec::new(),
            },
            Arc::new(|_, _| {}),
        );
        let mut captions = Captions::default();
        supervisor.want(Some(SpeechModel::Medium.into()), &mut captions);
        assert_eq!(captions.status().phase, Phase::Failed);
        let problem = captions.status().problem.clone().unwrap();
        assert!(problem.render(Language::English).contains("couldn't start"));
    }
}
