// Play 스토어 휴대전화 스크린샷을 통째로 올린다(기존 것은 지워진다).
// 사용법: node tools/play_screenshots.mjs <이미지1> <이미지2> ...
// 인증: PLAY_SERVICE_ACCOUNT 환경변수, 없으면 .secrets/play-service-account.json
import {createReadStream} from 'node:fs';
import path from 'node:path';
import {google} from 'googleapis';

const PACKAGE_NAME = 'com.yjy.anime_checker_flutter';
const LANGUAGE = 'ko-KR';
const TYPE = 'phoneScreenshots';
const root = path.resolve(import.meta.dirname, '..');
const files = process.argv.slice(2);

if (!files.length) {
  console.error('사용법: node tools/play_screenshots.mjs <이미지1> <이미지2> ...');
  process.exit(1);
}

const auth = new google.auth.GoogleAuth({
  keyFile:
    process.env.PLAY_SERVICE_ACCOUNT ||
    path.join(root, '.secrets', 'play-service-account.json'),
  scopes: ['https://www.googleapis.com/auth/androidpublisher'],
});
const androidpublisher = google.androidpublisher({version: 'v3', auth});
const {data: edit} = await androidpublisher.edits.insert({
  packageName: PACKAGE_NAME,
});

// 순서를 그대로 맞추려면 한 번 비우고 올린 순서대로 넣는 수밖에 없다.
await androidpublisher.edits.images.deleteall({
  packageName: PACKAGE_NAME,
  editId: edit.id,
  language: LANGUAGE,
  imageType: TYPE,
});
for (const file of files) {
  await androidpublisher.edits.images.upload({
    packageName: PACKAGE_NAME,
    editId: edit.id,
    language: LANGUAGE,
    imageType: TYPE,
    media: {mimeType: 'image/png', body: createReadStream(path.resolve(file))},
  });
  console.log(`올림: ${path.basename(file)}`);
}
const {data: committed} = await androidpublisher.edits.commit({
  packageName: PACKAGE_NAME,
  editId: edit.id,
});
console.log(`스크린샷 ${files.length}장 반영 완료 (edit ${committed.id})`);
