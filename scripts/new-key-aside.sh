#!/usr/bin/env bash
# 솔라피 새 API Key(v3)를 어사이드로 만들어 .env 에 바로 넣는다 — 키 값은 화면·채팅·로그에 안 찍힘
#   bash scripts/new-key-aside.sh            처음 셋업 · IP가 바뀌어 막혔을 때(403 허용되지 않은 IP) 둘 다 이걸로
#   EXPIRY=1일 bash scripts/new-key-aside.sh  시험용(1일 뒤 저절로 만료)
# 종료코드: 0 = 새 키 넣고 잔액 확인까지 끝 · 2 = 사람 차례(로그인·2차 비밀번호) · 1 = 오류
#
# 왜 이렇게 하나 (2026-12-10 솔라피 콘솔 실측):
# - 새 키는 「API Key (v3)」뿐. 문자·RCS 발송 권한을 고르면 「서버의 고정 IP」를 1개 이상 등록해야 한다(모든 IP 불가)
# - 노트북은 와이파이가 바뀌면 공인 IP가 바뀐다 → 그때마다 「지금 IP」로 새 키를 만들어 갈아 끼우는 게 제일 단순하다
# - API SECRET은 만든 직후 한 번만 보인다 → 사람이 옮겨 적지 않고 봇이 그 화면에서 바로 파일로 넣는다
set -euo pipefail
SKILL_DIR="${SKILL_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
ENV_PATH="$SKILL_DIR/.env"
EXPIRY="${EXPIRY:-만료일 없음}"   # 1일 · 7일 · 30일 · 90일 · 180일 · 365일 · 만료일 없음
MEMO="봇 키 $(date +%Y%m%d-%H%M)"
command -v aside >/dev/null || { echo "✗ aside(어사이드 CLI)가 없어요. 봇 설치 때 깐 어사이드가 필요해요"; exit 1; }

# 권한: 문자·알림톡 등 발송 + 조회만. 연락처(개인정보)·CRM 등은 안 고른다
Q(){ python3 -c 'import json,sys;print(json.dumps(sys.argv[1], ensure_ascii=False))' "$1"; }
MEMO_J=$(Q "$MEMO"); EXPIRY_J=$(Q "$EXPIRY")
JS=$(cat <<EOF
const MEMO=${MEMO_J}, EXPIRY=${EXPIRY_J};
const PERMS=['문자 발송','RCS 발송','알림톡 발송','브랜드 메시지 발송','그 밖의 발송 발송','메시지 조회','카카오 조회','발신번호 조회','파일 조회','파일 변경','잔액 · 충전 내역 조회','단가 조회','발송 한도 조회'];
const wait=ms=>new Promise(r=>setTimeout(r,ms));
const tabs=await listBrowserTabs(); const s=tabs.find(x=>/console\.solapi\.com/.test(x.url||''));
const p = s ? await attachBrowserTab(s.targetId) : await openTab('https://console.solapi.com/credentials');
await p.goto('https://console.solapi.com/credentials'); await wait(3500);
const body=await p.evaluate(()=>document.body.innerText);
if (/로그인이 필요합니다|솔라피 로그인/.test(body)) { console.log('STATUS=LOGIN'); }
else {
  await p.evaluate(()=>{window.alert=()=>{};window.confirm=()=>true});
  await p.getByText('새로운 API KEY',{exact:false}).first().click(); await wait(2500);
  const d=p.locator('[role=dialog]');
  for (const k of ['메시지 · 채널','연락처 · 파일','계정 관리']) { await d.locator('button',{hasText:k}).first().click().catch(()=>{}); await wait(500); }
  const miss=await p.evaluate((want)=>{const d=document.querySelector('[role=dialog]'); const out=[]; for(const w of want){const i=[...d.querySelectorAll('input[type=checkbox]')].find(x=>(x.getAttribute('aria-label')||'')===w); if(!i){out.push(w);continue} if(!i.checked) i.click(); if(!i.checked) out.push(w)} return out},PERMS);
  if (miss.length) console.log('WARN=권한 칸 못 찾음: '+miss.join(', '));
  await d.getByText('현재 접속 IP',{exact:false}).first().click(); await wait(600);
  let tx=await p.evaluate(()=>document.querySelector('[role=dialog]').innerText);
  if (/아직 등록한 IP가 없습니다/.test(tx)) { await d.locator('button',{hasText:'추가'}).first().click(); await wait(800); }
  tx=await p.evaluate(()=>document.querySelector('[role=dialog]').innerText);
  const ip=(tx.match(/(\d+\.\d+\.\d+\.\d+)\/32/)||[])[1]||'';
  await d.getByText('90일',{exact:true}).first().click(); await wait(700);
  await p.getByRole('option',{name:EXPIRY}).first().click().catch(async()=>{await p.getByText(EXPIRY,{exact:true}).last().click()}); await wait(600);
  await d.locator('input[placeholder="예) 결제 서버"]').fill(MEMO);
  if (!ip) { console.log('STATUS=ERR 현재 IP 등록 실패'); }
  else {
    await d.locator('button',{hasText:'API Key 생성'}).first().click(); await wait(4000);
    const now=await p.evaluate(()=>document.body.innerText);
    if (/2차 비밀번호|2차 인증/.test(now)) { console.log('STATUS=2FA'); }
    else {
      const vals=await p.evaluate((memo)=>{const rows=[...document.querySelectorAll('*')].filter(e=>(e.innerText||'').includes(memo)&&/만료일/.test(e.innerText||'')); rows.sort((a,b)=>a.innerText.length-b.innerText.length); if(!rows[0]) return []; return [...rows[0].querySelectorAll('*')].filter(e=>e.children.length===0).map(e=>(e.textContent||'').trim()).filter(v=>/^[A-Za-z0-9]{16,}$/.test(v))},MEMO);
      console.log('IP='+ip); console.log('VALS='+JSON.stringify(vals));
    }
  }
}
EOF
)
OUT=$(aside repl "$JS" 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
if grep -q "STATUS=LOGIN" <<<"$OUT"; then
  echo "🙋 사람 차례 — 솔라피 로그인이 필요해요."
  echo "   봇: aside exec \"https://console.solapi.com/credentials 를 사람이 보는 탭에 열고, 로그인 화면이면 사람에게 넘겨서 로그인해 달라고 해. 끝나면 '됐어'라고만 답해\""
  echo "   로그인이 끝나면 이 스크립트를 다시 돌려요"; exit 2
fi
if grep -q "STATUS=2FA" <<<"$OUT"; then
  echo "🙋 사람 차례 — 솔라피가 2차 비밀번호를 물어요. 어사이드 탭에서 직접 넣고, 끝나면 이 스크립트를 다시 돌려요"; exit 2
fi
grep -q "STATUS=ERR" <<<"$OUT" && { grep -o "STATUS=ERR.*" <<<"$OUT"; exit 1; }
grep -o "WARN=.*" <<<"$OUT" || true
VALS=$(grep -o 'VALS=.*' <<<"$OUT" | head -1 | cut -c6-); IP=$(grep -o 'IP=[0-9.]*' <<<"$OUT" | head -1 | cut -c4-) || true
[ -n "$VALS" ] || { echo "✗ 새 키 값을 화면에서 못 읽었어요. 솔라피 콘솔 API Key 목록에 「$MEMO」 키가 생겼는지 보고, 생겼으면 그 키는 지우고 다시 돌려요"; exit 1; }
# .env 에 KEY·SECRET 만 바꿔 넣기 (SOLAPI_SENDER 등 다른 줄은 그대로). 값은 출력 안 함
VALS="$VALS" ENV_PATH="$ENV_PATH" python3 - <<'PY'
import json, os, re
v = json.loads(os.environ["VALS"]); p = os.environ["ENV_PATH"]
key = [x for x in v if x.startswith("NCS")] or [x for x in v if len(x) < 30]
sec = [x for x in v if x not in key]
if not key or not sec: raise SystemExit("✗ Key·Secret 두 값을 가르지 못했어요 (찾은 개수 %d)" % len(v))
lines = open(p).read().splitlines() if os.path.exists(p) else []
lines = [l for l in lines if not re.match(r"\s*SOLAPI_API_(KEY|SECRET)\s*=", l)]
lines = [f"SOLAPI_API_KEY={key[0]}", f"SOLAPI_API_SECRET={sec[0]}"] + lines
open(p, "w").write("\n".join(lines) + "\n"); os.chmod(p, 0o600)
print(f"✅ .env 에 새 키를 넣었어 (Key {len(key[0])}자 · Secret {len(sec[0])}자, 값은 안 찍음)")
PY
echo "   허용 IP: $IP · 만료: $EXPIRY · 메모: $MEMO"
grep -q "^SOLAPI_SENDER=0" "$ENV_PATH" || echo "   ⚠️ SOLAPI_SENDER(발신번호)가 비어 있어요. 주인에게 발신번호를 물어 .env 에 넣어요"
cd "$SKILL_DIR" && env -u SOLAPI_API_KEY -u SOLAPI_API_SECRET bun run scripts/balance.ts >/tmp/.solapi-bal.$$ 2>&1 && { echo "✅ 잔액 조회로 연결 확인 — 새 키가 돌아요"; rm -f /tmp/.solapi-bal.$$; } || { echo "✗ 잔액 조회 실패:"; sed -E 's/[A-Za-z0-9]{20,}/●/g' /tmp/.solapi-bal.$$ | tail -5; rm -f /tmp/.solapi-bal.$$; exit 1; }
echo "   옛 키는 솔라피 콘솔에 남아 있어요. 지우려면 2차 비밀번호가 필요해서 주인이 직접 지워요(메모로 구분)"
