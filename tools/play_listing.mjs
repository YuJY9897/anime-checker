// Play 스토어 등록정보(짧은 설명·긴 설명)를 읽거나 바꾼다.
// 사용법: node tools/play_listing.mjs get
//         node tools/play_listing.mjs set <짧은설명파일> <긴설명파일>
// 인증: PLAY_SERVICE_ACCOUNT 환경변수, 없으면 .secrets/play-service-account.json
import {readFile} from 'node:fs/promises';
import path from 'node:path';
import {google} from 'googleapis';

const PACKAGE_NAME = 'com.yjy.anime_checker_flutter';
const LANGUAGE = 'ko-KR';
const root = path.resolve(import.meta.dirname, '..');
const [mode, shortArg, fullArg] = process.argv.slice(2);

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

if (mode === 'get') {
  const {data} = await androidpublisher.edits.listings.get({
    packageName: PACKAGE_NAME,
    editId: edit.id,
    language: LANGUAGE,
  });
  console.log(`제목: ${data.title}`);
  console.log(`\n짧은 설명\n${data.shortDescription}`);
  console.log(`\n긴 설명\n${data.fullDescription}`);
  // 읽기만 했으므로 편집 세션을 버린다.
  await androidpublisher.edits.delete({
    packageName: PACKAGE_NAME,
    editId: edit.id,
  });
} else if (mode === 'set') {
  if (!shortArg || !fullArg) {
    console.error('사용법: node tools/play_listing.mjs set <짧은설명파일> <긴설명파일>');
    process.exit(1);
  }
  const shortDescription = (await readFile(path.resolve(shortArg), 'utf8')).trim();
  const fullDescription = (await readFile(path.resolve(fullArg), 'utf8')).trim();
  // 제목은 건드리지 않으려고 지금 값을 그대로 다시 보낸다.
  const {data: current} = await androidpublisher.edits.listings.get({
    packageName: PACKAGE_NAME,
    editId: edit.id,
    language: LANGUAGE,
  });
  await androidpublisher.edits.listings.update({
    packageName: PACKAGE_NAME,
    editId: edit.id,
    language: LANGUAGE,
    requestBody: {
      language: LANGUAGE,
      title: current.title,
      shortDescription,
      fullDescription,
      video: current.video,
    },
  });
  const {data: committed} = await androidpublisher.edits.commit({
    packageName: PACKAGE_NAME,
    editId: edit.id,
  });
  console.log(`등록정보 갱신 완료 (edit ${committed.id})`);
} else {
  console.error('사용법: node tools/play_listing.mjs get | set <짧은설명파일> <긴설명파일>');
  process.exit(1);
}
