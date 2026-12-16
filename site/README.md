# OpenSkydive website

[openskydive.opendevsociety.org](https://openskydive.opendevsociety.org/) uses Cloudflare Workers Static Assets. The Worker redirects HTTP page requests to HTTPS and passes secure requests to the assets binding. The static root is `public/`. The simulated commands run in the browser without an AI account, microphone, or access to the desktop.

## Local preview

From this directory run `python3 -m http.server 8146 --bind 127.0.0.1 --directory public` and open [localhost](http://127.0.0.1:8146/). With the repository’s npm dependencies and Vivaldi installed, run `node check.cjs` in another terminal. To test production, run `node check.cjs https://openskydive.opendevsociety.org/`.

## Deployment

Use Wrangler with the Open Dev Society account. Check `npx wrangler whoami` before deploying. Run `npx wrangler deploy --dry-run` and then `npx wrangler deploy` from this directory. The custom domain and assets directory are defined in [wrangler.jsonc](wrangler.jsonc). The repository’s macOS build workflow does not deploy the website.

## Assets

The parachute and sky were drawn for this project. The app icon comes from the Mac build. Geist, Inter and Instrument Serif are bundled with their licenses. The Apple and GitHub marks come from [Simple Icons](https://simpleicons.org/) and identify the platform and repository host.

The illustrated cursor and the painted landscapes in the checklist and drawing demos are original artwork for this site. The AI provider icons in [public/providers](public/providers) come from [Lobe Icons](https://github.com/lobehub/lobe-icons) under the [MIT license](public/providers/lobe-license.txt). Brand names and logos identify compatible providers. The provider picker changes the explanation on this page only.


## Search and documentation

The homepage and five guides are static HTML with independent canonical URLs. When adding a guide, link it from the homepage and relevant guides, update the list of document paths in `wrangler.jsonc`, include its canonical URL in `public/sitemap.xml` and add a short description in `public/llms.txt`. Keep modification dates tied to real content changes. Verify the live HTTP redirect, HTML and sitemap after Cloudflare finishes deploying.
