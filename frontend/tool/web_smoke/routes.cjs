// What Vercel does with a request, read from frontend/vercel.json the way
// Vercel reads it: the file is compiled by Vercel's own `@vercel/routing-utils`
// (`getTransformedRoutes`, the step its build runs), and the compiled routes are
// walked in its order: the redirects and headers that come first, then the
// files, then the rewrite (checked against the files again), else a 404.
// Used by the smoke test's server and by routes.test.cjs, so what they judge is
// what Vercel will do, never a hand-read of the `source` patterns.
'use strict';
const fs = require('fs');
const path = require('path');
const { getTransformedRoutes } = require('@vercel/routing-utils');

const VERCEL_JSON = path.join(__dirname, '../../vercel.json');

function read(file = VERCEL_JSON) {
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

function compile(file = VERCEL_JSON) {
  return compileConfig(read(file));
}

function compileConfig(config) {
  const { routes, error } = getTransformedRoutes({
    redirects: config.redirects,
    rewrites: config.rewrites,
    headers: config.headers,
  });
  if (error) throw new Error(`vercel.json does not compile: ${JSON.stringify(error)}`);
  return routes;
}

/// The answer to a GET of [url]: `{ redirect: {status, location} }`, or
/// `{ file }` (a path of the build, served as it is, or the page the rewrite
/// names), or `{ notFound: true }`; always with the `headers` the routes add.
/// [exists] says whether a path is a file of the build.
function resolve(routes, url, exists) {
  const headers = {};
  let at = url;
  for (const route of routes) {
    if (route.handle === 'filesystem') {
      if (exists(at)) return { file: at, headers };
      continue;
    }
    if (route.handle) continue;
    const match = new RegExp(route.src).exec(at);
    if (!match) continue;
    Object.assign(headers, route.status ? {} : route.headers || {});
    if (route.status && route.headers && route.headers.Location) {
      const location = route.headers.Location.replace(/\$(\d+)/g, (_, n) => match[Number(n)] || '');
      return { redirect: { status: route.status, location }, headers };
    }
    if (route.dest) {
      at = route.dest;
      if (!route.check || exists(at)) return { file: at, headers };
      return { notFound: true, headers };
    }
    if (!route.continue) break;
  }
  return { notFound: true, headers };
}

const TRY_IT_BUILD = path.join(__dirname, '../try_it_build.sh');

/// The try-it links, from the one list in tool/try_it_build.sh:
/// `[{ name, flags: [...], headers: { Name: value } }]`.
function tryItLinks(file = TRY_IT_BUILD) {
  const text = fs.readFileSync(file, 'utf8');
  const list = /^links=\(\n([\s\S]*?)^\)/m.exec(text);
  if (!list) throw new Error(`${file} has no links=( ... ) list`);
  return list[1].split('\n').filter((l) => l.trim()).map((line) => {
    const [name, flags, headers] = JSON.parse(line.trim()).split('|').map((f) => f.trim());
    return {
      name,
      flags: flags ? flags.split(/\s+/) : [],
      headers: Object.fromEntries(
        (headers || '').split(';').filter((h) => h.trim()).map((h) => {
          const at = h.indexOf(':');
          return [h.slice(0, at).trim(), h.slice(at + 1).trim()];
        }),
      ),
    };
  });
}

module.exports = { read, compile, compileConfig, resolve, tryItLinks };
