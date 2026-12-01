"""Crash and ANR reports from Google Play (Play Developer Reporting API):
the latest error reports, with their stack traces, and the error issues
they group into, written to a folder. Works below the Console's "not enough
data" threshold, as long as the service account may view app information
and the Reporting API is enabled for its Google Cloud project.

Needs PLAY_SA (the service account JSON the release workflows use) and
google-auth. Usage: crashes.py <out dir> [days]
"""
import datetime
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

from google.oauth2 import service_account
from google.auth.transport.requests import Request

APP = 'apps/com.dingo.darkroom'
API = 'https://playdeveloperreporting.googleapis.com/v1beta1/'


def get(path, tok, params):
    url = API + path + '?' + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={'Authorization': f'Bearer {tok}'})
    try:
        with urllib.request.urlopen(req) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        print(f'{path}: HTTP {e.code} {e.read().decode(errors="replace")[:600]}', file=sys.stderr)
        return {}


def main():
    out, days = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 30
    os.makedirs(out, exist_ok=True)
    creds = service_account.Credentials.from_service_account_info(
        json.loads(os.environ['PLAY_SA']), scopes=['https://www.googleapis.com/auth/playdeveloperreporting'])
    creds.refresh(Request())
    tok = creds.token
    end = datetime.datetime.now(datetime.timezone.utc).replace(minute=0, second=0, microsecond=0)
    start = end - datetime.timedelta(days=days)
    span = {}
    for k, t in (('startTime', start), ('endTime', end)):
        for f in ('year', 'month', 'day', 'hours'):
            span[f'interval.{k}.{f}'] = getattr(t, 'hour' if f == 'hours' else f)
    issues = get(f'{APP}/errorIssues:search', tok, {'pageSize': 50, **span})
    with open(os.path.join(out, 'issues.json'), 'w') as f:
        json.dump(issues, f, indent=2)
    for i in issues.get('errorIssues', []):
        print('issue', i.get('type'), i.get('errorReportCount'), i.get('distinctUsers'), i.get('cause'),
              '|', i.get('location'), '| versions', i.get('lastAppVersion', {}))
    reports = get(f'{APP}/errorReports:search', tok, {'pageSize': 50, **span})
    with open(os.path.join(out, 'reports.json'), 'w') as f:
        json.dump(reports, f, indent=2)
    for n, r in enumerate(reports.get('errorReports', [])):
        print('report', r.get('type'), r.get('eventTime'), r.get('appVersion', {}), r.get('deviceModel', {}),
              r.get('osVersion', {}))
        with open(os.path.join(out, f'report_{n:02d}.txt'), 'w') as f:
            f.write(json.dumps({k: v for k, v in r.items() if k != 'reportText'}, indent=2) + '\n\n')
            f.write(r.get('reportText', ''))
    if not issues.get('errorIssues') and not reports.get('errorReports'):
        print(f'no crash or ANR reports in the last {days} days')


if __name__ == '__main__':
    main()
