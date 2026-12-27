from playwright.sync_api import sync_playwright
from pathlib import Path
import tempfile
with sync_playwright() as p:
    browser=p.chromium.launch(executable_path='/usr/bin/chromium',args=['--no-sandbox'])
    page=browser.new_page()
    page.on('pageerror',lambda e: print(e))
    page.route('http://localhost/**',lambda route:route.fulfill(path='simulator.html',content_type='text/html'))
    page.goto('http://localhost/')
    for i in range(6):
        page.select_option('#exercise',index=i)
        assert page.inner_text('#count')=='8'
    assert page.evaluate('detect(Array(500).fill([0,0,0]),.2,.4,.8).peaks.length')==0
    page.click('#reset')
    page.click('#play')
    page.wait_for_timeout(150)
    assert page.inner_text('#count')=='0'
    page.click('#reset')
    page.click('form button')
    page.reload()
    with page.expect_download() as download:
        page.click('#csv')
    csv=download.value.path().read_text()
    assert csv.endswith(',Biceps curl,8,12,8'), repr(csv)
    page.set_viewport_size(dict(width=375,height=800))
    assert page.evaluate('document.body.scrollWidth')<=375
    browser.close()
