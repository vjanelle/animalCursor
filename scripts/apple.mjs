import { sign } from 'node:crypto';

const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');

export async function apple(path) {
  const now = Math.floor(Date.now() / 1000);
  const header = encode({ alg: 'ES256', kid: process.env.ASC_KEY_ID, typ: 'JWT' });
  const body = encode({ iss: process.env.ASC_ISSUER_ID, aud: 'appstoreconnect-v1', iat: now, exp: now + 300 });
  const token = header + '.' + body;
  const signature = sign('sha256', Buffer.from(token), {
    key: process.env.ASC_PRIVATE_KEY, dsaEncoding: 'ieee-p1363'
  }).toString('base64url');

  const response = await fetch('https://api.appstoreconnect.apple.com/v1/' + path, {
    headers: { Authorization: 'Bearer ' + token + '.' + signature },
    redirect: 'error', signal: AbortSignal.timeout(30000)
  });
  if (!response.ok) throw new Error('Apple API returned ' + response.status + ' for ' + path);
  return response.json();
}
