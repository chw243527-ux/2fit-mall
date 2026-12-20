import asyncio, json
from pathlib import Path
from playwright.async_api import async_playwright

OUT = Path('/home/ubuntu/2fit_mall_work_recovered/mobile_test_artifacts')
OUT.mkdir(exist_ok=True)

async def main():
    errors=[]
    failed_responses=[]
    async with async_playwright() as p:
        browser = await p.chromium.launch(headless=True, executable_path='/usr/bin/chromium', args=['--no-sandbox'])
        device = p.devices['iPhone 13']
        context = await browser.new_context(**device, locale='ko-KR', timezone_id='Asia/Seoul')
        page = await context.new_page()
        page.on('console', lambda msg: errors.append(f'console:{msg.type}:{msg.text}') if msg.type == 'error' else None)
        page.on('pageerror', lambda exc: errors.append(f'pageerror:{exc}'))
        page.on('response', lambda response: failed_responses.append(f'{response.status} {response.url}') if response.status >= 400 else None)
        try:
            await page.goto('https://nextr.co.kr/#/checkout', wait_until='domcontentloaded', timeout=60000)
        except Exception as exc:
            errors.append(f'navigation:{exc}')
        await page.wait_for_timeout(20000)
        await page.screenshot(path=str(OUT/'checkout_route_iphone13.png'), full_page=False)
        # Close announcement modal if present.
        for text in ['확인', '닫기']:
            loc=page.get_by_text(text, exact=True)
            if await loc.count():
                try:
                    await loc.first.click(timeout=3000)
                    break
                except Exception: pass
        await page.wait_for_timeout(1500)
        info = await page.evaluate('''() => ({
          viewport: {width: innerWidth, height: innerHeight, dpr: devicePixelRatio},
          doc: {width: document.documentElement.scrollWidth, height: document.documentElement.scrollHeight},
          bodyOverflowX: getComputedStyle(document.body).overflowX,
          links: [...document.querySelectorAll('a')].map(a => ({text:(a.innerText||'').trim(), href:a.href})).filter(x => x.text).slice(0,80)
        })''')
        # Try likely group/custom order links.
        candidates = page.get_by_text('단체주문', exact=False)
        clicked = False
        for i in range(min(await candidates.count(), 10)):
            try:
                await candidates.nth(i).click(timeout=2500)
                await page.wait_for_timeout(1500)
                clicked=True
                break
            except Exception: pass
        if clicked:
            await page.screenshot(path=str(OUT/'group_attempt_iphone13.png'), full_page=False)
            info['afterGroupClickUrl']=page.url
            info['afterGroupText']=(await page.locator('body').inner_text())[:4000]
        (OUT/'checkout_route_info.json').write_text(json.dumps(info, ensure_ascii=False, indent=2))
        (OUT/'console_errors.txt').write_text('\n'.join(errors))
        (OUT/'failed_responses.txt').write_text('\n'.join(sorted(set(failed_responses))))
        print(json.dumps({'url':page.url,'clickedGroup':clicked,'viewport':info['viewport'],'doc':info['doc'],'consoleErrors':len(errors),'failedResponses':len(set(failed_responses)),'artifacts':str(OUT)}, ensure_ascii=False))
        await browser.close()

asyncio.run(main())
