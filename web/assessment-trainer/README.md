# Assessment Trainer

A practice app for the multi-day selection process for officers in Germany. German user interface, runs in any browser, no installation and no account.

![Start page](screenshot.jpg)

## What you can practise

- **Computer test:** Language, arithmetic, number series, figures, logic, maths and concentration. Most tasks are generated, so they do not run out, and the level adapts to you.
- **Questionnaire:** Open questions and agreement statements.
- **Eye test:** A print-out with Landolt rings for 4 metres distance. A self-check, not a medical test.
- **Group task, short talk and interview:** With time limits, notes and typical follow-up questions.
- **Knowledge:** Quiz and flash cards about the Bundeswehr and an example role in logistics, as of December 2026.

## Run it

Open `index.html` in a browser, or start a small server:

```bash
python3 -m http.server 8000    # then open http://localhost:8000
```

Your results stay in the local storage of your browser.

The app was first built as a Claude artifact. The simulated group and interview, the feedback on free answers, dictation and reading aloud only work there. Everywhere else these buttons are hidden and the rest works without them.

## Files

| File | Content |
|---|---|
| `index.html` | Page and styles |
| `app.js` | Navigation, practice modes, progress |
| `gen.js` | Generators for tasks and figures |
| `bank.js` | Questions, texts and notes |
| `seh.js` | Eye test, including the PDF |

There is no build step. To add questions, extend the lists in `bank.js`. The format is described above each list.

## Please note

This is a private project. It is not connected to the Bundeswehr. All questions are my own, none are original test questions.
