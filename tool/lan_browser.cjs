// Run through lan_browser.dart. No test automation is shipped to the players.
const { chromium } = require('playwright-core');
const { createInterface } = require('node:readline');
const assert = require('node:assert/strict');

async function run() {
  const browser = await chromium.launch({channel:process.env.TEST_BROWSER || 'chrome',headless:true});
  const lines = createInterface({input:process.stdin});
  const next = lines[Symbol.asyncIterator]();
  const errors = [], players = new Map();
  const button=(p,name)=>p.getByRole('button',{name,exact:true});
  try {
    for (const name of ['北湖','南桥','东风']) {
      const p = await browser.newPage({ viewport:{width:812,height:375},isMobile:true,hasTouch:true });
      p.setDefaultTimeout(7000);
      p.on('pageerror', e=>errors.push(e.message));
      players.set(name,p);
      await p.goto(process.argv[2]);
      await p.getByPlaceholder('你的昵称').fill(name);
      await p.locator('.choice').nth(players.size+4).tap();
      await button(p,'加入房间').tap();
      await button(p,'准备').tap();
      if(players.size<3) await button(p,'取消准备').waitFor();
    }
    for(const p of players.values()) {
      await p.locator('.hand .card').first().waitFor();
      assert.equal(await p.locator('.hand .card').count(),27);
      assert.equal(await p.locator('.unplayed').count(),0);
      assert.match(await p.locator('#turnClock').innerText(), /^剩余 \d+ 秒$/);
    }
    const first=players.values().next().value;
    await first.locator('img.portrait').first().evaluate(img=>img.decode());
    assert.equal(await first.locator('.actions img.portrait').getAttribute('src'),'/avatar/5');
    const before=await first.locator('.hand .card').allTextContents();
    await first.reload();
    await first.locator('.hand .card').first().waitFor();
    assert.deepEqual(await first.locator('.hand .card').allTextContents(),before);
    console.log('3 guests joined, hand restored after refresh');
    if(process.env.GUEST_PREVIEW) await first.screenshot({path:process.env.GUEST_PREVIEW,fullPage:true});
    let seen = new Set(), moves=0, passChecked=false;
    // Refresh can cause a second notification for the same pending turn.
    let pending = next.next();
    const revealed = Promise.all([...players.values()].map(async p=>{
      await p.locator('.seat .unplayed .card').first().waitFor({timeout:80000});
      return (await p.locator('.unplayed').allTextContents()).sort();
    }));
    const done = first.getByText(/走牌顺序/).waitFor({timeout:80000}).then(()=>({done:true}));
    for(;;){
      const message=await Promise.race([pending,done]);
      if(message.done)break;
      pending=next.next();
      const p=players.get(message.value);
      if(!await p.getByText(/轮到你/).isVisible()){
        const nextTurn=await Promise.race([p.getByText(/轮到你/).waitFor().then(()=>true),pending.then(()=>false),done.then(()=>false)]);
        if(!nextTurn)continue;
      }
      seen.add(message.value);
      const waiting = moves === 0 && [...players.values()].find(other=>other!==p);
      if(waiting){
        await waiting.locator('.seat.on').filter({hasText:message.value}).waitFor();
        await waiting.locator('.hand .card').first().tap();
        assert.equal(await waiting.locator('.hand .chosen').count(),1);
      }
      if(await p.locator('#passPrompt').isVisible()){
        assert.match(await p.locator('#passPrompt').innerText(),/无牌可接 · \d 秒后自动过牌/);
        await button(p,'过牌').tap();
        moves++;
        continue;
      }
      await button(p,'提示').tap();
      if(!passChecked && await button(p,'过牌').isEnabled() && await button(p,'出牌').isEnabled()){
        const count=await p.locator('.hand .chosen').count();
        await button(p,'过牌').tap();
        await button(p,'确认过牌').waitFor();
        await button(p,'继续选牌').tap();
        assert.equal(await p.locator('.hand .chosen').count(),count);
        passChecked=true;
      }
      await button(p,await button(p,'出牌').isEnabled()?'出牌':'过牌').tap();
      if(waiting){
        await waiting.locator('.seat.on').filter({hasText:message.value}).waitFor({state:'hidden'});
        assert.equal(await waiting.locator('.hand .card').first().evaluate(c=>c.classList.contains('chosen')),true);
        if(await button(waiting,'清除').isVisible())await button(waiting,'清除').tap();
        console.log('Waiting guest kept the preselected card after another player moved');
      }
      moves++;
    }
    const hands=await revealed;
    assert.deepEqual(hands[0],hands[1]);
    assert.deepEqual(hands[0],hands[2]);
    const results=[];
    for (const p of players.values()){
      await p.getByText(/走牌顺序/).waitFor();
      assert.equal(await p.locator('.unplayed').count(),0);
      results.push(await p.locator('main').innerText());
    }
    assert.equal(new Set(results).size,1);
    assert.doesNotMatch(results[0], /undefined|NaN/);
    assert.equal(seen.size,3);
    assert.ok(passChecked);
    assert.deepEqual(errors,[]);
    console.log(moves+' browser moves, all guests agree\n'+results[0]);
  } finally {
    lines.close();
    process.stdin.destroy();
    await browser.close();
  }
}
run().catch(e=>{console.error(e);process.exitCode=1});
