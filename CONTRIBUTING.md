# Contributing

Thanks for helping. For anything bigger than a small fix, [open an issue](https://github.com/ashishpapanai/RepWAVE/issues/new/choose) or a [discussion](https://github.com/ashishpapanai/RepWAVE/discussions) first, so you don't build something that can't be merged.

## Set up the checks

Run this once after cloning. It needs Node.js 22 or later and nothing else:

```bash
git config core.hooksPath .githooks
```

Each commit then takes a second or two to check for secret keys, personal recordings, files over 3 MB, merge markers, code that doesn't parse, missing offline files and failing tests. Every pull request runs the same checks, plus the Swift tests.

If a check is wrong about your change, commit with `git commit --no-verify` and explain why in the pull request.

## What gets merged

- **One change per pull request**, as small as it can be. No unrelated reformatting or renaming.
- **You tested it.** Say what you did and on which device or browser.
- **Claims have evidence.** If you say the counter is more accurate, show the numbers, the data and the command that produces them.
- **No new dependencies** without agreeing on it in an issue first.

## Using AI tools

AI help is welcome. You're responsible for all of it:

- Read and understand every line, and be able to explain it in review in your own words.
- Run it. "It should work" isn't a test.
- Check that every function, link, number and source is real.
- Cut comments that repeat the code, unused options and text nobody needs.

Pull requests that look generated and untested may be closed without a detailed review.

## Rules for some parts of the code

The [wiki](https://github.com/ashishpapanai/RepWAVE/wiki/Contributing) lists what to update together, such as the exercise catalog, search, and the rep counter's Swift, Java and JavaScript versions.
