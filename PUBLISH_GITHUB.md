# Publish MoveYears on GitHub

MoveYears has its own public repository, separate from MoveGrow's (named `MoveWell` in these notes until
2026-11-29; the Xcode project inside it still is):

`https://github.com/seesaw-earth/MoveYears`

Check that the name is free under `seesaw-earth` before publishing.

## If this folder is a clone of MoveGrow

The `.git` folder in this tree still has MoveGrow's history and `origin` pointing at
`https://github.com/seesaw-earth/MoveGrow`. Keep that history (MoveYears is built on it) but give the remote another
name, so nothing is pushed to MoveGrow by mistake:

```bash
git remote rename origin movegrow
```

## Automated path on your Mac

From the project root, with GitHub CLI installed and authenticated:

```bash
./Scripts/publish-github.sh
```

The script will:

1. initialize a local `main` repository if needed and commit the current source;
2. create `seesaw-earth/MoveYears` as a **public** repository and push it (it stops if `origin` is any other repository);
3. configure GitHub Pages from the `/docs` folder;
4. print the privacy, support and home URLs.

Do **not** create the `v1.0.0` tag until the public source exactly matches the Xcode archive submitted to App Store Connect.

## Public URLs (used by the app's Settings)

- Repository: `https://github.com/seesaw-earth/MoveYears`
- Privacy: `https://seesaw-earth.github.io/MoveYears/privacy.html`
- Support: `https://seesaw-earth.github.io/MoveYears/support.html`
- Home: `https://seesaw-earth.github.io/MoveYears/`

GitHub Pages can take a short time to become reachable after its first deployment.
