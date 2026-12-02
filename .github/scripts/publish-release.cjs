const { createHash } = require('node:crypto');
const { readFile } = require('node:fs/promises');

const assetName = 'Orchard-Explorer-macOS-arm64.zip';
const marker = '<!-- orchard-explorer-first-launch -->';

function firstLaunchNotes(minimumOS) {
  return `${marker}
## Install on an Apple silicon Mac

This download requires macOS ${minimumOS} or later. Apple has not notarized this build.

1. Download **${assetName}** from this release’s assets. Double-click the ZIP if your browser hasn’t already extracted it.
2. Drag **Orchard Explorer.app** into **Applications**, then double-click it there.
3. If macOS says it can’t verify the app and you trust this download, open **System Settings → Privacy & Security**, scroll to **Security**, click **Open Anyway**, and confirm. The option appears after you try to open the app. After approval, you can open this copy normally.

A managed Mac may restrict this option. [Apple’s first-launch guidance](https://support.apple.com/en-us/102445)`;
}

module.exports = async function publishRelease({ github, context, archivePath, expectedDigest, minimumOS }) {
  const zip = await readFile(archivePath);
  if (createHash('sha256').update(zip).digest('hex') !== expectedDigest) {
    throw new Error('Downloaded ZIP differs from the verified macOS build.');
  }

  const repos = github.rest.repos;
  const release = context.payload.release;
  const target = { ...context.repo, release_id: release.id };

  async function getPublishedRelease() {
    const { data } = await repos.getRelease(target);
    if (data.id !== release.id || data.draft || data.tag_name !== release.tag_name) {
      throw new Error('Release ID, tag or publication status changed since this workflow started.');
    }
    return data;
  }

  const current = await getPublishedRelease();
  const assets = await github.paginate(repos.listReleaseAssets, target);
  let asset = assets.find(item => item.name === assetName);
  if (!asset) {
    if (current.immutable) {
      throw new Error('This published release is immutable. Its assets must be attached before publication.');
    }
    const response = await repos.uploadReleaseAsset({
      ...target, name: assetName, data: zip,
      headers: { 'content-type': 'application/zip' },
    });
    asset = response.data;
  }
  if (asset.state !== 'uploaded' || asset.uploader?.login !== 'github-actions[bot]' ||
      asset.digest !== `sha256:${expectedDigest}`) {
    throw new Error(`Cannot verify ${assetName} on the release. Inspect the existing asset and use “Re-run failed jobs” to retry with the original ZIP.`);
  }

  const body = (await getPublishedRelease()).body ?? '';
  if (!body.split(/\r?\n/).includes(marker)) {
    await repos.updateRelease({
      ...target,
      body: `${body}${body ? '\n\n' : ''}${firstLaunchNotes(minimumOS)}`,
    });
  }
};
