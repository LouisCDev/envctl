// The application being previewed. Edit it in a pull request and a temporary copy appears.
const escape = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

exports.handler = async () => ({
  statusCode: 200,
  headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' },
  body: `<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${escape(process.env.ENV_NAME)} preview</title>
<body style="font:16px/1.6 system-ui;max-width:32rem;margin:3rem auto;padding:0 1rem">
<h1>Preview environment: ${escape(process.env.ENV_NAME)}</h1>
<p>Commit <code>${escape(process.env.COMMIT)}</code></p>
<p>This copy was created by envctl and deletes itself when its time is up.</p>`,
});
