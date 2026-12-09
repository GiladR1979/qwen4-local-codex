# Continuing chats in the Codex apps

A chat you start with `qwen` on the PC is stored by Codex on the PC. The tested setup could open that same chat in:

- the Codex desktop app on the PC
- the Codex iPhone app, which controls the PC's Codex app remotely

The iPhone Codex app does not talk to llama-server by itself. It drives the desktop app on the PC. The desktop app only sees the provider that is in the main `config.toml`. The CLI profile is not enough for the app. The installer writes that provider block. If it is missing, the app says **Model provider unavailable (qwen-local)**.

## Move from the CLI to the app

1. In the CLI, finish or pause the turn.
2. Type `/exit` so the CLI lets go of the thread.
3. Open the Codex desktop app on the PC. The thread is in the list.
4. Continue there. The model list comes from `http://127.0.0.1:8091/codex/models`. The catalog task has to be running. It starts at sign-in.

Only one writer can hold a thread. If you leave the CLI open on that thread, the app says **This is open in another app**. Exit the CLI first. The same rule applies in reverse: leave the app's thread before you `qwen resume` it in the terminal.

## The iPhone Codex app

Install the Codex app on the iPhone and sign in to the same Codex account the PC uses. The tested behavior was: the phone shows the PC's threads and can continue them, once the PC app has the `qwen-local` provider.

The phone still needs the PC awake, the Qwen server running, and the catalog server running. Tailscale is not what carries this path. Codex's own remote control is. Tailscale is for SSH and for the llama-server web page.

## The model may name the wrong model

The model cannot see which weights are loaded. It can read `config.toml`. Your default `model` line is still your normal OpenAI model, on purpose, so ordinary Codex chats do not switch. A local thread may claim it is that default model. The thread's provider is `qwen-local` and the model slug is `qwen4-35b-a3b`. Trust the profile and the catalog, not the model's self-description.

## Mac CLI

On the Mac, `qwen` runs the Codex CLI on the Mac, pointed at the PC's llama-server. Those threads are stored on the Mac, not in the PC app. The tested notes used the Mac function that way. They did not describe the Mac Codex desktop app as a client of this server. This repo does not configure the Mac app.
