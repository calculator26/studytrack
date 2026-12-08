/* site_approval.sql: a held account sees the waiting screen and loads nothing;
   an approved one boots as normal; a held one is let in by the 30 s check.
     node _test/held.js */
const { setup } = require('./browser');
(async () => {
  const b = await setup();
  const fails = [];
  const check = (ok, what) => { if (!ok) fails.push(what); };

  const open = async (q, clock) => {
    const p = await b.newPage({ viewport: { width: 1200, height: 800 } });
    const errs = [];
    p.on('pageerror', e => errs.push(e.message));
    if (clock) await p.clock.install();
    await p.goto(b.base + '/_test/index.html' + q, { waitUntil: 'networkidle' });
    await p.waitForTimeout(1200);
    return { p, errs };
  };
  const vis = (p, id) => p.evaluate(i => !document.getElementById(i).classList.contains('hide'), id);

  { const { p, errs } = await open('');
    check(await vis(p, 'app'), 'approved: the app shows');
    check(!(await vis(p, 'pending')), 'approved: no waiting screen');
    check(!errs.length, 'approved: no page errors ' + errs.join('; '));
    await p.close(); }

  { const { p, errs } = await open('?held=1');
    check(await vis(p, 'pending'), 'held: waiting screen shows');
    check(!(await vis(p, 'app')), 'held: app stays hidden');
    check(/Lewis Christie/.test(await p.textContent('#pend-lede')), 'held: greets them by name');
    check((await p.evaluate(() => (window.DB && DB.profiles || []).length)) === 0, 'held: nothing loaded');
    check(!errs.length, 'held: no page errors ' + errs.join('; '));
    await p.close(); }

  { const { p, errs } = await open('?held=1&letin=1', true);
    check(await vis(p, 'pending'), 'let in: starts on the waiting screen');
    await p.clock.fastForward(31000);
    await p.waitForTimeout(1500);
    check(await vis(p, 'app'), 'let in: the app opens after the next check');
    check(!errs.length, 'let in: no page errors ' + errs.join('; '));
    await p.close(); }

  await b.close();
  if (fails.length) { console.log('FAIL\n' + fails.join('\n')); process.exit(1); }
  console.log('held ok');
})().catch(e => { console.error(e); process.exit(1); });
