#!/usr/bin/env python3
"""Scheduled follow-up for photo.pdf.scan 1.0.3 (build 6).

Muhammad ordered the upload; Google Play is already sent. Apple build 6 was
uploaded 2026-12-15 but stayed in PROCESSING for hours, so this runs on a
schedule: while the build is still processing it exits quietly, once VALID it
attaches the build and submits version + 6 Pro products + subscription group
in one review submission (via asc_submit.py), then disables its own workflow.
Idempotent: a version already WAITING_FOR_REVIEW is left alone.
"""
import os
import subprocess
import sys

import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_publish import Client, app_id, attach, find_build, say, version_id

SHORT = '1.0.3'
BUILD = '6'
WORKFLOW = 'asc_autosubmit.yml'


def disable_self():
    token = os.environ.get('GH_TOKEN') or os.environ.get('GITHUB_TOKEN')
    repo = os.environ.get('GITHUB_REPOSITORY')
    if not token or not repo:
        say('workflow', 'no GH token/repo env; leaving schedule enabled')
        return
    r = requests.put(
        'https://api.github.com/repos/%s/actions/workflows/%s/disable'
        % (repo, WORKFLOW),
        headers={'Authorization': 'Bearer ' + token,
                 'Accept': 'application/vnd.github+json'})
    say('workflow', 'disable self -> %s' % r.status_code)


def main():
    client = Client(os.environ['ASC_KEY_P8'], os.environ['ASC_KEY_ID'],
                    os.environ['ASC_ISSUER_ID'])
    app = app_id(client, os.environ['BUNDLE_ID'])
    ver, state = version_id(client, app, SHORT)
    say('version', '%s state=%s' % (SHORT, state))
    if state in ('WAITING_FOR_REVIEW', 'IN_REVIEW', 'PENDING_APPLE_RELEASE',
                 'READY_FOR_SALE', 'PROCESSING_FOR_APP_STORE'):
        say('done', 'already submitted (%s); nothing to do' % state)
        disable_self()
        return 0
    for b in client.all('/v1/builds', **{'filter[app]': app, 'limit': 20,
                                         'sort': '-uploadedDate'}):
        a = b['attributes']
        say('builds', 'version=%s processing=%s uploaded=%s expired=%s'
            % (a.get('version'), a.get('processingState'),
               a.get('uploadedDate'), a.get('expired')))
    try:
        for u in client.all('/v1/apps/%s/buildUploads' % app,
                            **{'limit': 20, 'sort': '-createdDate'}):
            a = u['attributes']
            say('upload', '%s %s/%s state=%s created=%s errors=%s'
                % (u['id'], a.get('cfBundleShortVersionString'),
                   a.get('cfBundleVersion'), a.get('state'),
                   a.get('createdDate'), a.get('errors')))
    except Exception as exc:  # diagnostic only
        say('upload', 'buildUploads list failed: %s' % exc)
    build = find_build(client, app, SHORT, BUILD)
    if not build:
        say('build', 'build %s not found in App Store Connect' % BUILD)
        return 1
    processing = build['attributes'].get('processingState')
    say('build', '%s processingState=%s uploaded=%s'
        % (BUILD, processing, build['attributes'].get('uploadedDate')))
    if processing == 'PROCESSING':
        say('wait', 'still processing; next scheduled run will retry')
        return 0
    if processing != 'VALID':
        say('blocker', 'build %s is %s; needs diagnosis/rebuild'
            % (BUILD, processing))
        return 1
    attach(client, ver, build['id'], dry_run=False)
    say('submit', 'running asc_submit.py submit %s' % SHORT)
    here = os.path.dirname(os.path.abspath(__file__))
    rc = subprocess.call([sys.executable,
                          os.path.join(here, 'asc_submit.py'),
                          'submit', SHORT])
    if rc != 0:
        say('blocker', 'asc_submit.py exited %d' % rc)
        return rc
    ver2, state2 = version_id(client, app, SHORT)
    say('version', 'after submit state=%s' % state2)
    if state2 == 'WAITING_FOR_REVIEW':
        disable_self()
        return 0
    return 1


if __name__ == '__main__':
    sys.exit(main())
