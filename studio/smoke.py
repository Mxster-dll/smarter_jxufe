"""End-to-end smoke test for the published layout and the embedded Flutter canvas."""
import sys
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

url=sys.argv[1].rstrip('/')+'/'
with sync_playwright() as pw:
    browser=pw.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1440,'height':940},has_touch=True)
    page.set_default_timeout(60000)
    errors=[]
    page.on('pageerror',lambda _: errors.append('page error'))
    page.on('console',lambda m: errors.append('console error') if m.type=='error' else None)
    page.on('response',lambda r: errors.append(r.status) if r.status>=400 else None)
    page.on('request',lambda r: errors.append('external') if urlsplit(r.url).scheme in ['http','https'] and urlsplit(r.url).netloc!=urlsplit(url).netloc else None)
    page.goto(url,wait_until='domcontentloaded')
    page.locator('.primary[href="#preview"]').first.click()
    page.wait_for_selector('.loading[hidden]',state='attached',timeout=720000)
    page.wait_for_timeout(900)
    frame=page.locator('#preview iframe')
    def wait(ms=580):
        page.wait_for_timeout(ms)
    def select(scene):
        page.locator('[data-scene="'+scene+'"]').click()
        wait()
    def feedback(text):
        page.wait_for_function("s=>document.querySelector('.feedback').textContent.includes(s)",arg=text,timeout=6000)
        print('OK',text,flush=True)
    def click(x,y,touch=False):
        rect=frame.bounding_box()
        (page.touchscreen.tap if touch else page.mouse.click)(x+rect['x'],y+rect['y'])
        wait()
    def drag(x,y,end):
        r=frame.bounding_box()
        page.mouse.move(r['x']+x,r['y']+y)
        page.mouse.down()
        page.mouse.move(r['x']+end,r['y']+y,steps=14)
        page.mouse.up()
        wait(840)

    assert frame.bounding_box()['width']==590
    drag(470,318,38)
    feedback('第 9 周')
    click(499,26)
    click(420,356)
    feedback('第 8 周')
    click(75,124)
    click(143,253)
    click(530,611)
    feedback('调课记录 1 条')
    select('publicQuery')
    click(120,250)
    feedback('已带入 周一 1 节')
    click(67,324)
    feedback('固定空档')
    select('classroomFree')
    drag(270,142,413)
    feedback('个节次')
    select('aa')
    click(114,464)
    click(140,336)
    page.keyboard.press('Control+a')
    page.keyboard.type('98')
    click(529,612)
    feedback('已重新结算')
    page.locator('#reset').click()
    feedback('已还原')
    select('schedule')
    page.locator('#shade').click()
    for color in page.locator('[data-accent]').all():
        color.click()
    page.locator('#zoom').click()
    wait()
    assert page.locator('.live.zoom').count()==1
    page.locator('#zoom').click()
    for width in [1440,1024,1000,900,800,768,390,320]:
        page.set_viewport_size(dict(width=width,height=844))
        wait(180)
        assert page.evaluate("document.documentElement.scrollWidth<=innerWidth"),width
    page.locator('.modes').evaluate('e=>e.scrollIntoView({behavior:"instant"})')
    wait()
    click(frame.bounding_box()['width']-22,28,True)
    feedback('第 9 周')
    assert page.locator('[data-service]').count()==33
    assert page.locator('.switches button').count()==6
    for button in page.locator('.switches button').all():
        button.click()
    page.locator('[data-service="aa"] .open-detail').click()
    page.get_by_text('在客户端演示中试试 →').click()
    assert page.locator('[data-scene=aa]').get_attribute('aria-pressed')=='true'
    assert not errors,errors
    print('PASS: Flutter edits, linked availability, bill, reset, display controls, eight widths, touch and feature link')
    browser.close()
