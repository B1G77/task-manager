# docs/ — maintainer notes

This folder is the GitHub Pages site (branch `main`, folder `/docs`), served at
<https://b1g77.github.io/task-manager/>. It is not shipped with the app, and
`_config.yml` keeps this note and `limitations.md` out of the built site.

## Files

| File | Purpose |
|:--|:--|
| `index.html` | The whole site: one self-contained page, inline CSS, no JavaScript, no web fonts, no external requests. |
| `screenshot-*.png` | Real captures of the app (dark mode, large window, `screencapture -o -l <window id>`). The Processes shot has Background processes collapsed so only macOS's own processes show; the Energy shot is cropped to the summary cards. Check every new capture for personal data before committing. |
| `limitations.md` | The honest list of what macOS does not expose. The site and README link to it on GitHub. |
| `icon*.png`, `og-image.png` | Icons and the social preview card. |
| `sitemap.xml`, `robots.txt` | For search engines. |

## If the repo moves

The site URL and the repo URL are written out in `index.html`, `sitemap.xml`,
`robots.txt`, the root `README.md` and `CONTRIBUTING.md`. Find them with:

```bash
grep -rn "B1G77\|b1g77" --include="*.html" --include="*.md" --include="*.xml" --include="*.txt" .
```

## Rules

- The download links point at `releases/latest/download/TaskManager.dmg`, so the
  release asset must keep that exact name.
- The DMG is not notarized. The site, README and release notes must keep saying
  so and keep the "Open Anyway" steps.
- Credit the original project (yatindma/task-manager-for-mac, MIT) on the site and
  in the README.
