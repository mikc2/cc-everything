import { getCurrentWindow } from "@tauri-apps/api/window";
import React from "react";
import ReactDOM from "react-dom/client";
import "./i18n.ts";
import SettingsApp from "./settings/SettingsApp.tsx";
import StripApp from "./strip/StripApp.tsx";
import "./styles.css";

// One bundle for both windows; the label says which this is.
const isStrip = getCurrentWindow().label === "strip";
document.documentElement.classList.add(isStrip ? "strip-window" : "settings-window");

const root = document.getElementById("root");
if (!root) throw new Error("index.html has no #root");

ReactDOM.createRoot(root).render(<React.StrictMode>{isStrip ? <StripApp /> : <SettingsApp />}</React.StrictMode>);
