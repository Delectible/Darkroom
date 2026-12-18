"""Makes a batch of one-time-use App Store codes that unlock Darkroom Pro for
free (offer codes on the `darkroom_pro` in-app purchase), for giveaways.

    KEY_ID=.. ISSUER=.. KEY_FILE=AuthKey.p8 python3 tool/appstore/pro_codes.py COUNT DAYS OUT.csv

Run by .github/workflows/pro-codes.yml, which encrypts OUT.csv before it
leaves the runner (this repo is public: the codes must never show in a log
or a plain artifact). This script never prints a code.

Needs, once, in App Store Connect: an active offer code on Darkroom Pro
named "Friend Code" (In-App Purchases > Darkroom Pro > Offer Codes: free, every
country, any customer). This only adds batches of codes to it. A batch's
codes can be redeemed until DAYS from now (Apple allows up to 6 months).

Needs PyJWT and cryptography (pip install pyjwt cryptography).
"""
import datetime
import os
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
from testflight_external import API, BUNDLE, call, token  # noqa: E402

OFFER = os.environ.get('OFFER_NAME', 'Friend Code')
PRODUCT = 'darkroom_pro'
ROOT = API.rsplit('/v1', 1)[0]


def fail(msg):
    print(f'::error::{msg}')
    sys.exit(1)


def values(batch):
    """The batch's codes as CSV text, once Apple has made them (else None)."""
    req = urllib.request.Request(
        f'{API}/inAppPurchaseOfferCodeOneTimeUseCodes/{batch}/values',
        headers={'Authorization': f'Bearer {token()}', 'Accept': 'text/csv'},
    )
    try:
        with urllib.request.urlopen(req) as r:
            text = r.read().decode('utf-8')
            return text if text.strip() else None
    except urllib.error.HTTPError as e:
        if e.code in (404, 409):  # still being made
            return None
        fail(f'Reading the codes failed: HTTP {e.code} {e.read()[:300]!r}')


def main(count, days, out):
    # (Apple makes one-time codes only in these batch sizes)
    sizes = [500, 1000, 1500, 2000, 2500, 5000, 7500, 10000]
    if count not in sizes:
        fail(f'Apple makes one-time codes only in batches of {sizes}.')
    days = max(1, min(days, 180))

    status, apps = call('GET', f'/apps?filter[bundleId]={BUNDLE}')
    if status != 200 or not apps.get('data'):
        fail(f'App not found (HTTP {status}).')
    app = apps['data'][0]['id']

    _, iaps = call('GET', f'/apps/{app}/inAppPurchasesV2?filter[productId]={PRODUCT}')
    if not iaps.get('data'):
        fail(f'In-app purchase {PRODUCT} not found.')
    iap = iaps['data'][0]['id']

    status, offers = call('GET', f'{ROOT}/v2/inAppPurchases/{iap}/offerCodes?limit=200')
    if status != 200:
        fail(f'Listing offer codes failed (HTTP {status}): {offers}')
    names = [o['attributes'].get('name') for o in offers.get('data', [])]
    offer = next(
        (o for o in offers.get('data', []) if o['attributes'].get('name') == OFFER and o['attributes'].get('active', True)),
        None,
    )
    if offer is None:
        fail(
            f'No active offer code named "{OFFER}" on Darkroom Pro (found: {names or "none"}). Make it once in '
            'App Store Connect: In-App Purchases > Darkroom Pro > Offer Codes (free, every country).'
        )

    expires = (datetime.date.today() + datetime.timedelta(days=days)).isoformat()
    status, batch = call(
        'POST',
        '/inAppPurchaseOfferCodeOneTimeUseCodes',
        {
            'data': {
                'type': 'inAppPurchaseOfferCodeOneTimeUseCodes',
                'attributes': {'numberOfCodes': count, 'expirationDate': expires},
                'relationships': {'offerCode': {'data': {'type': 'inAppPurchaseOfferCodes', 'id': offer['id']}}},
            }
        },
    )
    if status not in (200, 201):
        fail(f'Making the codes failed (HTTP {status}): {batch}')
    batch_id = batch['data']['id']
    print(f'Batch {batch_id}: {count} codes, redeemable until {expires}. Waiting for Apple to make them...')

    for _ in range(60):  # up to 10 minutes
        text = values(batch_id)
        if text:
            with open(out, 'w', encoding='utf-8') as f:
                f.write(text)
            lines = [line for line in text.splitlines() if line.strip()]
            print(f'Got {len(lines)} lines of codes (not shown).')
            return
        time.sleep(10)
    fail(f'Apple had not made batch {batch_id} after 10 minutes; its codes are in App Store Connect.')


if __name__ == '__main__':
    main(int(sys.argv[1]), int(sys.argv[2]), sys.argv[3])
