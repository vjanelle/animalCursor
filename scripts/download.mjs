import { execFileSync } from 'node:child_process';
import { appendFileSync, writeFileSync } from 'node:fs';
import { setTimeout as wait } from 'node:timers/promises';
import { apple } from './apple.mjs';

const product = 'e2b15bac-9c14-4b00-afe3-92ca544dbdc4';
const workflow = '585E8FF5-19B6-44FF-8133-930D5AFAA081';
const { BUILD_URL, BUILD_SHA, ASC_ISSUER_ID, GITHUB_OUTPUT } = process.env;
const url = new URL(BUILD_URL);
const id = url.pathname.split('/').pop();
const path = '/teams/' + ASC_ISSUER_ID + '/apps/6852953276/ci/builds/' + id;
if (url.href !== 'https://appstoreconnect.apple.com' + path ||
    !/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)) throw new Error('Unexpected Apple build URL');

const run = await apple('ciBuildRuns/' + id + '?include=sourceBranchOrTag,workflow,product');
const related = type => run.included.find(item => item.type === type);
const ref = related('scmGitReferences')?.attributes;
const result = run.data.attributes;
if (result.completionStatus !== 'SUCCEEDED' || result.sourceCommit.commitSha !== BUILD_SHA ||
    related('ciProducts')?.id !== product || related('ciWorkflows')?.id !== workflow ||
    ref?.kind !== 'TAG' || ref.canonicalName !== 'refs/tags/' + ref.name) {
  throw new Error('Build does not match the expected release workflow, tag and commit');
}

const tag = ref.name;
const match = /^v?(\d+\.\d+\.\d+)(-rc\.\d+)?$/.exec(tag);
if (!match) {
  console.log('Skipping a non-version tag.');
  process.exit(0);
}
const commit = execFileSync('git', ['rev-parse', '--verify', ref.canonicalName + '^{commit}'], {encoding:'utf8'}).trim();
if (commit !== BUILD_SHA) throw new Error('The tag moved after the build');
console.log('Verified Xcode Cloud build', result.number, tag, commit);

async function findArchive() {
  const actions = await apple('ciBuildRuns/' + id + '/actions');
  for (const action of actions.data) {
    if (action.attributes.completionStatus !== 'SUCCEEDED') continue;
    const artifacts = await apple('ciBuildActions/' + action.id + '/artifacts');
    const archive = artifacts.data.find(item =>
      item.attributes.fileType === 'STAPLED_NOTARIZED_ARCHIVE' &&
      item.attributes.fileName === 'AnimalCursor.app.zip');
    if (archive) return archive.attributes.downloadUrl;
  }
}

// Apple may report success before the notarized export is indexed.
for (let attempt = 0; attempt < 12; attempt++) {
  const download = await findArchive();
  if (download) {
    if (new URL(download).protocol !== 'https:') throw new Error('Expected HTTPS for the archive');
    // The signed URL authorizes this request. Never forward the API token.
    const file = await fetch(download, {signal: AbortSignal.timeout(90000)}).catch(() => null);
    if (!file?.ok) throw new Error('Could not download the notarized archive');
    writeFileSync('.build/export.zip', Buffer.from(await file.arrayBuffer()));
    appendFileSync(GITHUB_OUTPUT, 'tag=' + tag + '\nversion=' + match[1] + '\ncandidate=' + Boolean(match[2]) + '\n');
    process.exit(0);
  }
  await wait(10000);
}
throw new Error('No stapled notarized archive was available after two minutes');
