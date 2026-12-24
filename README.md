<p align="center"><img src="docs/media/logo.webp" width="112" alt="The Suflör icon: lines of an answer under the notch of a Mac"></p>

<h1 align="center">Suflör</h1>

<div align="center">

**A teleprompter from the best version of you.**

Suflör hears the question in a live call, shows it in your language and brings up your answer.

**Works directly with your agent.** Claude, Codex or Gemini knows you and prepares the meeting.

**[Install it →](#install)**

<img src="docs/media/film.webp" width="100%" alt="A teleprompter from the best version of you. A MacBook in a video call. At the bottom of the screen the question appears in Spanish, ¿Por qué es más alto el precio este año?, with the English words it was asked in. Then the notch opens with the prepared answer in English, which moves on line by line while you speak.">

<img src="docs/media/proof.webp" width="100%" alt="0.8 seconds, the typical time for the AI to start your answer. 88 percent of prepared answers found, even when asked in other words. Agent first: Claude, Codex or Gemini already knows you and prepares the meeting.">

<sub><a href="#check-it-yourself">How the figures were measured</a></sub>

</div>

## The answer you remember too late

https://github.com/user-attachments/assets/5d3521e7-befe-4a8b-a073-315730fc056e

You prepare for a call that matters: a client, an investor, an interview. Then it begins, perhaps in a language that is not your own. The question comes in other words than you expected, your best answer is in a document behind the window, and it comes back to you after you have hung up.

So let your agent prepare the call, and let Suflör listen. When the question comes, your own answer is there and moves on while you speak. You look at the person and not for your notes.

## Three things at once

<img src="docs/media/three.webp" width="100%" alt="In your language: the question in Spanish while they are still talking. In your words: the answer you prepared, which follows your voice line by line. Nothing left out: you stop too early, and the point you skipped comes back, here fixed for two years.">

A question nobody prepared gets a suggestion written from your own notes, marked **AI**. When only you can know the answer, it is an honest sentence that gives you time.

## Your agent prepares, Suflör shows

There is no form to fill in. The agent you already use does the work, and Suflör gives it the instruction and checks the format of what it writes.

<img src="docs/media/steps.webp" width="100%" alt="1, name the meeting and press Copy instruction. 2, your agent does the work: it reads your files, looks up the other side, writes the questions they will ask and asks you only what you alone can know; the notch then says Harbour Line, Ready. 3, when a call begins, say which meeting it is and press Listen; nothing is heard before. 4, after the call press Copy what was really asked and hand it back to your agent.">

An agent that cannot write files, such as one in the browser, replies with one block: copy it and press **Paste its reply**.

## What it is for

Any call where the other side asks and you have to answer. Your agent begins every brief with the same four questions: with whom is it and what are they to you, what is it for, what do you want to have at the end, and when is it.

| Kind | For example | What your agent prepares |
|---|---|---|
| **General** | a contract, a customer, a project kickoff | the other side, what was agreed before, the questions they will ask and your answers |
| **Job interview** | you are the candidate | all of that, and your CV as plain facts, what the listing asks for, the employer |
| **Startup pitch** | you are the founder | all of that, and the twelve questions investors ask, from the market to what could kill you |
| **Breakup** | it is not you, it is me | the reason, the cat, the Netflix password, and what to say to "Are you reading this?" |

[`agent/meeting`](agent/meeting) is what every meeting has. A folder in [`agent/kinds`](agent/kinds) only adds to it: a few lines and a template are a new kind after the next build, without a change in the code.

## Install

You need a Mac with Apple silicon, macOS 26, Xcode and a key from ElevenLabs or OpenRouter.

```sh
git clone https://github.com/yamancan/suflor.git && cd suflor
./build.sh
mv Suflor.app /Applications/
open /Applications/Suflor.app
```

To update, quit Suflör and delete the old app first; your briefs and keys stay.

The list under the notch opens by itself. Press **Allow** there first, so that macOS asks for the microphone and the sound of the Mac now and not in the call. Then press **Enter a key** and paste yours.

| You have | Who listens | Who translates and answers |
|---|---|---|
| **ElevenLabs and OpenRouter** (recommended) | ElevenLabs, which learns the names in your brief | OpenRouter |
| **OpenRouter** | OpenRouter (alpha) | OpenRouter |
| **ElevenLabs** | ElevenLabs | Claude Code or Codex, which you are signed in to in your terminal |

If one fails, Suflör falls back in order: OpenRouter, Claude, Codex. In Settings you can choose who goes first and which model writes. Claude and Codex run on your existing terminal sign-in, with their tools disabled.

## During a call

| Key | What it does |
|---|---|
| <kbd>⌥</kbd> <kbd>←</kbd> / <kbd>→</kbd> | the question before, the next one |
| <kbd>⌥</kbd> <kbd>↑</kbd> / <kbd>↓</kbd> | the line before, the next one |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>T</kbd> | hide or show the transcript |
| <kbd>⌥</kbd> <kbd>esc</kbd> | hide or show everything |

The arrows belong to Suflör only while there is something on the panel, and <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>T</kbd> only during a call.

What the other side says has a box of its own. Drag it to the left, to the right or to the bottom of the screen, pull its corners to resize it, and make its text smaller or larger with the two letters that appear when you point at it.

## How it works

```mermaid
flowchart LR
    S[Sound of the call] --> T[Speech to text]
    M[Your microphone] --> T
    T --> C[The other side, in your language]
    T --> Q{Prepared?}
    Q -->|yes| P[Your answer, word for word]
    Q -->|no| W[A suggestion from your brief, marked AI]
    P --> R[A reminder of what you left out]
```

- **The brief** is a folder of Markdown files in `~/Suflor/briefs`: `index.md` says who, when, in which languages and why; `qa.md` holds the questions and your answers. Any other `.md` file is background. Every brief stands alone.
- **Your answers stay yours.** Suflör shows them as they are written and never changes them.

## Privacy

- **Sound** goes to the service whose key you entered, to be turned into text, from the moment you start listening until you stop it; after a call it stops by itself. ElevenLabs also gets up to 40 names and terms from your brief to hear them right.
- **Text** goes to whoever answers: what is said and the brief in use. What looks like a phone number, an e-mail address or a password in the brief is taken out first. When you open a kept call, the AI writes a report on it.
- **On your Mac:** keys are in the Keychain, briefs in your home folder. A call is kept only if you switch it on, as text or with **Record sound** also as audio, in `~/Library/Application Support/Suflor`.
- **Shared screens:** Suflör asks macOS to leave its panel, transcript and windows out of screenshots and shared screens. Meeting apps decide for themselves whether they follow that, so try it in yours first.
- **Consent:** follow local recording and transcription laws and your meeting or workplace rules.

## Check it yourself

| Claim | How to see it |
|---|---|
| Every part has its checks | `./check.sh` runs 196 checks in silence, without a key or the internet |
| It finds 88% of the prepared answers | 49 of 56 with OpenRouter on 24 December 2026: 22 of 24 in an invented [job interview](tests/Job%20interview), 14 and 13 of 16 in two runs of an invented [contract renewal](tests/General) |
| Your answer starts in 0.8 s | the median of the same three runs, nine of ten within a second; 1.1 to 1.4 s with Claude. Timed from the question as text |

To repeat the measurement, copy your OpenRouter key and run this after `./check.sh`. It costs a few cents.

```sh
pbpaste | SuflorChecks.app/Contents/MacOS/Suflor --measure
```

## The code

Start at [`Model`](Sources/App/Model.swift), which is what the panel shows. [`Ears`](Sources/Hear/Ears.swift) hears both sides, [`Call`](Sources/Keep/Call.swift) knows whether there is a call, and [`Line`](Sources/Think/Line.swift) is the one gate to every AI. The hard part is knowing when a question has ended and which answer it wants: [`Questions`](Sources/Think/Questions.swift). What your agent is told is in [`agent`](agent).

`./check.sh` runs everything, `./check.sh turns` one group. It needs `python3`, which comes with Xcode. `git config core.hooksPath .githooks` runs the checks and builds the app before every push.

## Licence

Source-available: you may read, use, change and share the code, also for your own work at a company. Selling it, or a product or service built on it, needs permission from [yamancan](https://github.com/yamancan): [MIT with the Commons Clause](LICENSE).

By opening a pull request you give your contribution under the plain [MIT licence](https://opensource.org/license/mit), without the Commons Clause, so that it can be part of every edition of Suflör. Found a security problem? See [SECURITY.md](SECURITY.md).
