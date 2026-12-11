# Owner's board

The owner does not read issues or pull requests. Anything that needs their eyes or a decision
goes on the board: big pictures, few plain words. Before and after pictures of anything
visible go here before it merges. Anything asked of them goes on the board when it is asked,
not only in chat.

The board is a private artifact page, "Midnight Village board":
https://claude.ai/artifact/45FhMHzBLaVpTG8zMgnmFt. Only the lead edits it.
Its files are `index.html` and the pictures in its `img` folder.

## Its sections

- **Waiting on you**: each decision, with pictures, its choices and what happens by default.
  A decision without a default is not ready to go up.
- **Built**: big pictures of what merged.
- **In progress**: what is being built now, one line each.
- **Done**: what is finished, one line each; old ones come off after a week or so.
- **This week**: the week's numbers (below).

Few words, big pictures. No issue numbers in titles.

## How the lead updates it

1. Read the live files (`index.html` and the `img` folder) from the artifact. Never edit a stale copy.
2. Edit them: change the text, add pictures to the `img` folder.
3. Republish from the live version (the artifact tool's `base_version`), so a change made
   since is never overwritten.

The owner's comments on the page wake the lead. The owner's "no"s after a build are added
by the lead on the private board, never in the repo.

## This week

`just week-numbers` prints the week's numbers from GitHub (`--end YYYY-MM-DD` ends the week
on another date, `--json` is for pasting). It reads only GitHub and takes about 2 minutes.
Each number has its plain line in the output; in short:

- hours from a pull request being opened to its merge, each and the median;
- rounds of fixes: GitHub records no review, so this counts pushes of new code that came
  after a push whose checks had all passed;
- false alarms: a check that failed, then passed on the same commit with no new code;
- check minutes: job time of every workflow run on a merged pull request's commits.

The lead pastes them under "This week" once a week.

## The older board

https://claude.ai/artifact/K5KpLD8VjvzBbYr5VjiBJK is kept. It shows one line pointing to the
live board and is never updated. It was driven by a database (items, answers, decisions);
nothing in this repository reads that database now, so its update instructions are gone.
Its page source and art stay as they were in `docs/dev/owner-board/`.
