"""Readies the App Store version being prepared for review, without
submitting it: App Review notes (Party Roll: what it is, how to try it, its
moderation), "no sign-in needed", and the age rating's user-generated
content answer. Prints what App Store Connect has for the rest (build,
What's new, privacy policy URL, age rating).

Env: ASC_KEY, ASC_KEY_ID, ASC_ISSUER; BUILD (attach that build); DRY=1 only reads.
Run by .github/workflows/appstore-prep.yml.
"""
import json
import os
import time
import urllib.error
import urllib.request

import jwt

BUNDLE = 'com.dingo.darkroom'
DRY = os.environ.get('DRY') == '1'

NOTES = """No account or sign-in is needed anywhere in Darkroom.

Party Roll, a shared event camera. From the camera, open the Corkboard and tap Party Roll. A host starts a party (needs Darkroom Pro, the in-app purchase; a sandbox purchase works) and invites guests with a QR code, link or code; guests join free, with no account. Everyone shoots with the party's cameras; photos are shared only with that party's guests and develop the morning after (or at once, if the host picks instant). Party photos are deleted from our server 30 days after the reveal.

What's sent: only for people who join or start a party: the party photos, the name they type and a random key made on the phone (no email, phone number or account). Nothing is sent for anyone who never uses Party Roll.

User-generated content safeguards (Guideline 1.2):
- Everyone agrees to the Party Roll rules (no objectionable content, no abusive users) before their first party.
- Report on any photo; Block a person (their photos are hidden for you).
- Hosts and co-hosts can remove photos and guests; a host's report, or two guests' reports, hides a photo for everyone at once.
- Every report reaches our moderators, who remove the photo or the person.
- Contact: darkroomphotoapp@gmail.com

New in 2.6: a Colour filter lens on every camera (five coloured glass filters on a wheel at the left of the viewfinder), clearer film names, gentler grain, and prints that develop on time. Nothing new is sent or collected."""

now = int(time.time())
TOKEN = jwt.encode({'iss': os.environ['ASC_ISSUER'], 'iat': now, 'exp': now + 1100, 'aud': 'appstoreconnect-v1'},
                   os.environ['ASC_KEY'], algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


def call(method, path, body=None):
    req = urllib.request.Request('https://api.appstoreconnect.apple.com' + path, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers={'Authorization': f'Bearer {TOKEN}', 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        print(f'::warning::{method} {path}: {e.code} {e.read().decode()[:1500]}')
        return None


def write(method, path, body):
    if DRY:
        print(f'(dry) {method} {path} {json.dumps(body)[:300]}')
        return {}
    return call(method, path, body)


app = call('GET', f'/v1/apps?filter[bundleId]={BUNDLE}')['data'][0]
app_id = app['id']
versions = call('GET', f'/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=5')['data']
for v in versions:
    print('Version', v['attributes']['versionString'], v['attributes']['appStoreState'])
prep = [v for v in versions if v['attributes']['appStoreState'] in
        ('PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED')]
if not prep:
    raise SystemExit('::error::No version being prepared')
vid = prep[0]['id']
build = call('GET', f'/v1/appStoreVersions/{vid}/build')
have = build and build.get('data') and build['data']['attributes'].get('version')
print('Build attached:', have)
want = os.environ.get('BUILD') or ''
if want and have != want:
    # (fastlane deliver attaches the build only when it submits)
    found = call('GET', f'/v1/builds?filter[app]={app_id}&filter[version]={want}&limit=5')
    found = [b for b in (found or {}).get('data', []) if b['attributes'].get('processingState') == 'VALID']
    if not found:
        print(f'::error::Build {want} not found or not processed')
    elif write('PATCH', f'/v1/appStoreVersions/{vid}/relationships/build',
               {'data': {'type': 'builds', 'id': found[0]['id']}}) is not None:
        print('BUILD ATTACHED', want)

detail = call('GET', f'/v1/appStoreVersions/{vid}/appStoreReviewDetail')
attrs = {'notes': NOTES, 'demoAccountRequired': False}
if detail and detail.get('data'):
    d = detail['data']
    print('Review contact:', {k: bool(d['attributes'].get(k)) for k in ('contactFirstName', 'contactLastName', 'contactEmail', 'contactPhone')})
    if write('PATCH', f"/v1/appStoreReviewDetails/{d['id']}",
             {'data': {'type': 'appStoreReviewDetails', 'id': d['id'], 'attributes': attrs}}) is not None:
        print('REVIEW NOTES SET')
else:
    if write('POST', '/v1/appStoreReviewDetails', {'data': {'type': 'appStoreReviewDetails', 'attributes': attrs,
             'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': vid}}}}}) is not None:
        print('REVIEW NOTES SET (new; contact details still to fill in)')

infos = call('GET', f'/v1/apps/{app_id}/appInfos')['data']
for info in infos:
    st = info['attributes'].get('appStoreState') or info['attributes'].get('state')
    print('App info', info['id'], st)
    for l in (call('GET', f"/v1/appInfos/{info['id']}/appInfoLocalizations?limit=50") or {}).get('data', []):
        if l['attributes']['locale'].startswith('en'):
            print('  Privacy policy URL', l['attributes'].get('privacyPolicyUrl'))
    age = call('GET', f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
    if not (age and age.get('data')):
        continue
    a = age['data']
    print('  Age rating now:', json.dumps(a['attributes'], sort_keys=True))
    if st in ('READY_FOR_SALE', 'READY_FOR_DISTRIBUTION'):
        continue
    want = {k: v for k, v in (('userGeneratedContent', True), ('messagingAndChat', False)) if k in a['attributes']}
    if not want:
        print('::warning::No userGeneratedContent field in the API: set it by hand')
    elif any(a['attributes'][k] != v for k, v in want.items()):
        if write('PATCH', f"/v1/ageRatingDeclarations/{a['id']}",
                 {'data': {'type': 'ageRatingDeclarations', 'id': a['id'], 'attributes': want}}) is not None:
            print('  AGE RATING SET', want)
    else:
        print('  Age rating already right', want)
