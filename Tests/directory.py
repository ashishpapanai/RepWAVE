from playwright.sync_api import sync_playwright
with sync_playwright() as p:
    browser=p.chromium.launch(executable_path='/usr/bin/chromium')
    page=browser.new_page(viewport={'width':375,'height':800})
    page.route('http://localhost/**',lambda route:route.fulfill(path='Directory.html',content_type='text/html'))
    page.goto('http://localhost/')
    assert page.locator('aside button').count()==585
    page.select_option('#mode','manual')
    assert page.locator('aside button').count()==169
    page.select_option('#mode','auto')
    page.fill('#query','standing band curl')
    assert page.inner_text('h2')=='Standing band curl'
    assert page.evaluate('document.body.scrollWidth')<=375
    page.fill('#query','unknown-exercise')
    assert 'No matches' in page.inner_text('article')
    browser.close()
    print('Directory smoke tests passed')
