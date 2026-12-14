#!/usr/bin/env bash
set -euo pipefail

# Builds an INTERNAL WAHA image with the Autonom.ia patch c2y-rich-3 (autonom-ia2/chat#1709):
# c2y-rich-1 (native list / location / contact, list replies) plus native poll and poll votes,
# media as media, calls / unknown messages / reactions / edits as structured data to Chatwoot,
# reactions and edits from Chatwoot (accepted only with the inbox HMAC signature), preformatted
# text (waha_text). Revision 2b: review fixes (poll.vote.failed, error note type, c2y_* signature
# with the raw body kept by main.js, 16 MB / 50 MP cap on image conversion).
# c2y-rich-3 (round 2): incoming media / album / location / contacts / quote / failed download /
# revoke / context (ephemeral, forwarded) / order as structured data next to the unchanged
# message, played receipt (c2y_played_at), event responses, link card with custom preview and
# event out (sendLinkCustomPreview, sendEvent). Media download retry is OFF unless
# WAHA_C2Y_MEDIA_RETRY=true.
# Revision 3b: review fixes (event responses only for events the connector sent, failed download
# only on media.error, from_me in waha_media_failed / waha_order, ephemeral expiration null when the
# message does not say). Same PATCH_ID (version.ts unchanged); the patch sha256 label tells them apart.
# c2y-rich-4 (revisions 3c/3d): view once notice (GOWS internal event -> customer message).
# c2y-rich-5: the view once notice only for inboxes whose app config has c2yViewOnceNotice: true
# (off = base behaviour); reactions and edits go to the conversation of the target message;
# waha_edit.timestamp (epoch seconds of the edit). The overlay is now ONE COPY layer (base + 1):
# c2y-rich-4 had one COPY per file (130 layers), above the overlay2/moby limit of 125.
# c2y-rich-6 (chat#2411): c2y-rich-5 ported to WAHA 2026.10.1 (built, only on a test engine).
# c2y-rich-7 (chat#2411): c2y-rich-5 ported to WAHA 2026.11.1, same behaviour:
# upstream afterMessageCreated kept next to the c2y hooks, @figuro -> @devlikeapro chatwoot-sdk, and two
# upstream changes neutralised so the panel sees what it saw on 2026.9.2: markAsReadOnPhoneReply off by
# default (#2385 turned it on), no group member tag in the message text (2026.10.1 added it) and a
# status posted to a group never becomes a ChatWoot message (2026.11.1 flags it as isGroupStatus).
# Mitigation until chat#3419: the five GOWS events 2026.10.1 turned into FAILED (TemporaryBan, ClientOutdated,
# ConnectFailure, CATRefreshError, StreamReplaced) only log, as on 2026.9.2; LoggedOut stays FAILED.
# c2y-rich-8 (chat#3325, #3421): read on my own phone tells Chatwoot (#2246, device_read), and deleting my own group
# message sends an empty sender (my participant comes as @lid on 2026.11.1; GOWS already takes it as me, this keeps
# it explicit). A received listMessage carries its options in waha_options (#3327), also when GOWS fills its body and
# TextMessage takes it. Buttons and the native flow list (interactiveMessage) stay as before until a real message
# proves their shape.
# c2y-rich-9 (chat#3325 step 5, #3326): brings the messages of a disconnected period on request of chat2you
# (c2y_history_pull / c2y_history_forget, signed like c2y_actions): reads the GOWS store, delivers one message at a
# time to chat2you's connector routes, and keeps the message mapping. No new table.
# c2y-rich-10 (chat#3325 step 6, #3327): a business message whose buttons are all links (cta_url) becomes a normal
# message with its text and the links at the end, instead of "unsupported" (real structure read on GOWS); with a banner
# (header media) it goes on as before, so the media is not lost. A contact
# whose JID gives no valid E.164 number goes by identifier, without phone_number (the panel answered 422). A WhatsApp
# AI assistant (@bot) keeps its own chat and contact, named "WhatsApp AI assistant", never the digits;
# its answers come as edits with no text, which create nothing (chat2you already ignores an edit without text).
# Business list / reply buttons stay as before until a real message proves their shape (c2y10.business.ts slot).
# c2y-rich-11 (chat#3419): the c2y-rich-7 mitigation becomes the env C2Y_FAILED_EVENTS. With 'true' the five events
# turn FAILED again and every FAILED reason (LoggedOut too) carries only event, code, expireSeconds and reason (no JID,
# name or whatsmeow text), so the panel tells a ban from a lost login through the global webhook (WHATSAPP_HOOK_*,
# session.status, HMAC). Unset or any other value: c2y-rich-10 behaviour. /api/server/version: failed_reason.
#
# Overlays ONLY the changed dist files (JS + .map, and 2 locale YAML) of WAHA 2026.11.1 (commit 985aa2de) + patch onto an
# EXPLICIT base image (digest or image ID). The base is never pulled implicitly. It never pushes,
# never deploys, never touches volumes or sessions. Files are read from images with
# docker create + docker cp, so no amd64 code runs on the build host.
#
# Usage:
#   WAHA_C2Y_BASE=<repo@sha256:...|sha256:<image id>> ./build-waha-c2y-rich.sh [image-tag]
# Optional:
#   WAHA_C2Y_DIST_DIR    pre-built patched dist (skips the node builder); verified against the reviewed hashes
#   WAHA_C2Y_PATCH       patch file for the builder (default: waha-2026.11.1-c2y-rich.patch next to this script)
#   WAHA_C2Y_NODE_IMAGE  builder node image, must already be local (default node:24.22.2-bookworm-slim)
#   WAHA_C2Y_BASE_SOURCE upstream reference of the base (e.g. repo@sha256:<digest>) when it was moved
#                        with docker save/load and only the local image ID is left; recorded as a label
#   WAHA_C2Y_OUT_DIR     write `docker save` of the final image + its sha256 there
#   WAHA_C2Y_SKIP_SMOKE=1  required when the docker daemon can not run linux/amd64 (smoke left to the canary)

IMAGE_TAG="${1:-autonomia-waha-c2y-rich:verify}"
BASE_IMAGE="${WAHA_C2Y_BASE:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIST_DIR="${WAHA_C2Y_DIST_DIR:-}"
PATCH_FILE="${WAHA_C2Y_PATCH:-$SCRIPT_DIR/waha-2026.11.1-c2y-rich.patch}"
NODE_IMAGE="${WAHA_C2Y_NODE_IMAGE:-node:24.22.2-bookworm-slim}"
BASE_SOURCE="${WAHA_C2Y_BASE_SOURCE:-$BASE_IMAGE}"
OUT_DIR="${WAHA_C2Y_OUT_DIR:-}"
SKIP_SMOKE="${WAHA_C2Y_SKIP_SMOKE:-0}"
NODE_VERSION="v24.22.2"
WAHA_REPO="https://github.com/devlikeapro/waha.git"
WAHA_TAG="2026.11.1"
WAHA_SHA="985aa2de9cadd2eb9320418b669da98ed69fba30"
PATCH_ID="c2y-rich-11"
# WAHA Plus is no longer a separate image ("Plus is now Core" since 2026.6, devlikeapro/waha README): the base is the
# public devlikeapro/waha:gows-2026.11.1, pinned here. Any other base is refused.
EXPECTED_BASE_DIGEST="sha256:21fe3a3be3f500764ab7705609ad045e147845726423e896a90f7ba4ca179b76"
ISSUE="chat#3419"
PLATFORM="linux/amd64"
EXPECTED_STAGE_FILES=150
SMOKE_KEY="c2y-rich-smoke-key-$$"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/waha-c2y-rich.XXXXXX")"
BUILDER_TAG="autonomia-waha-c2y-rich-builder:$$"
SMOKE="autonomia-waha-c2y-rich-smoke-$$"
BUILT_BUILDER=0
CONTAINERS=()

cleanup() {
  docker rm -f "$SMOKE" >/dev/null 2>&1 || true
  for c in "${CONTAINERS[@]+"${CONTAINERS[@]}"}"; do docker rm -f "$c" >/dev/null 2>&1 || true; done
  if [[ "$BUILT_BUILDER" == "1" ]]; then docker image rm -f "$BUILDER_TAG" >/dev/null 2>&1 || true; fi
  rm -rf "$TMP"
}
trap cleanup EXIT

fail() { echo "ERROR: $*" >&2; exit "${2:-1}"; }
sha() { sha256sum "$1" | awk '{print $1}'; }

for cmd in docker sha256sum awk; do command -v "$cmd" >/dev/null || fail "missing dependency: $cmd" 2; done
docker buildx version >/dev/null 2>&1 || fail "missing dependency: docker buildx" 2

#
# Reviewed hashes. BEFORE = WAHA 2026.11.1 unpatched dist, AFTER = with the patch.
# Built with node v24.22.2 + yarn 4.17.1 (yarn.lock of the tag, .nvmrc v24.22).
# "NEW" = file must not exist in the base. Only .js entries have a .map next to them.
#
RUNTIME_FILES=$(cat <<'EOF'
d15651b84a0f6e08fffbca4695520386eb786240d6d81985c273bd13b29b4f32 178a78caaf9621e567373ae426dc22295222d52d7dd218c4bcb7428dfc9bb104 apps/app_sdk/waha/WAHASelf.js
f2b920a68164eb5d2f032acd4a0ca021a93e0da703576760e59ca6643183173c 1156bb5bf5dddaa3616fd3e629b53d928c099e57d1fb8b3fb55a11f1488cff10 apps/chatwoot/api/chatwoot.webhook.controller.js
b95bb1438a2f83d5e33cd018df36af7bb939747886e80ac6ddd98090946a2333 6968a8fa0378d71307dd883a9072a5e1879949b104ca2b64a85f29bc369e01f7 apps/chatwoot/app.module.js
1173e2720e9a14de2a2e095f7be06bde06d935b020a031eab3a9bad4b927fb4f 4b599858c786cca6c034e8a9628d04deae4f4b3069d6edfe344a173910125721 apps/chatwoot/client/ContactService.js
857bc73880a485eec6d78b7b8c1f831e20e855bca884a999a6172aeb9d34484d ea0fe4ee002725cfe58f7b44e801686bf9f3a07b1df0d76f79b4b107cb61d4d6 apps/chatwoot/client/Conversation.js
760fc9256f4ca924ddc696538fe92418fe92837795d89b7ce7f89e81c4b54c80 b434ae1c05701fbe0f7452a29ba6db555dbd29ffcf6d10a0c6beced50f084922 apps/chatwoot/consumers/QueueName.js
7417b6f049b87482de35e14ac4c43aff187ffb28a291edb5aff865120b4ac04a 2df4403238e913cce70ae5a9baac272f021a84b06a8f4ed10dc790f347709d05 apps/chatwoot/consumers/inbox/message_created.js
df508d28a37dd944295d16cb07068e634d7b6c990636dacf55adc92857d439f5 6cf293caae44cdb71312d70aaf60b349f4ace440fd9a6e69abc7a97b14185ebd apps/chatwoot/consumers/inbox/message_deleted.js
6ace757861ec9188c654e97c8b541372d843a2b188e854f932f1fd4288c3e223 aa0f853f4960b59d4a18029961d0a7a392e92f23091d93ce2c0ccd247c658549 apps/chatwoot/consumers/waha/base.js
df4a6514754eeb5e851c9790c8a2aabe64470e963d55b7ca502d6cf020444ca0 bb02f2e999ffd7235151ac650b86ce603aed6e227c4cc416ec87c40e6ac2845e apps/chatwoot/consumers/waha/call.0.base.js
e65fc6b87b7ab3c6ae5567f67274bc0ffb14d1b2256e6c0a68aff42de40614dc 577bdf04b578f86e8fc283cb8a877e191e6546f405b7904194dbf612f80541f7 apps/chatwoot/consumers/waha/call.accepted.js
53202f31130b28d8be9a93467266216c9ca03e67158f52e9d0e114d4d02a3b34 d8402b23a20b2fb6b2beb0d144ac31b864589ed31123062ebc609e1972e3cf51 apps/chatwoot/consumers/waha/call.received.js
73eab2dc7814bb6d31532f1921fd53e38122478666092d590d6c60a7620e1cbf f86576452e1ed56e84a765c93a57a07ac75500ea7ec8d42297b46cabb9adefb5 apps/chatwoot/consumers/waha/call.rejected.js
894da6ec09c9072592f593f0003f89bd04f12e494b2f5694d0f16081088795fd 80d457e76c6f546e2ff2d67d8a22861fa990ccd07dac4a9913d6460c5f85972f apps/chatwoot/consumers/waha/message.ack.js
d70909d870561c81acb6d591d58180822bf912cf9f08e5bb56c2f271aa2c3b8b a0fc30db9009734388c47cadb6901a32cbee8d530d97be7ea4e508253f1ca97a apps/chatwoot/consumers/waha/message.any.js
75ee22b32d54bc46b986cb220431ce72ffdd5b6f8a54090ea446d38d83c26d1c 7ad9bd489708439ccb2fe4733ac41ce6e71394c33d4ba3ad3ac63db7cce28cb8 apps/chatwoot/consumers/waha/message.edited.js
35cdb434a95bd70648b34116f950a70b1c752df53733a6632d2d2ed46b910361 5b0268cf251334d12524e9bc7a1ed8f895944660b94d63ce3bc6167b90352442 apps/chatwoot/consumers/waha/message.reaction.js
608cf31ecff209302ae1b1c49b428ae42a364101ac4bb1008565593d5e3db8e5 6b19de72396fb11d9b66fe67bda7c682a85d36d80ac80674fecda9d97c8c4dda apps/chatwoot/consumers/waha/message.revoked.js
04a6fd09f0ea5f8f9766be27a74c56b508510842a3133399a79327029a940b96 1cd32f4df84b0d15c09e7c2c80e2c1f8f26f44aa9f7973b2fb6ea03cc5d304dd apps/chatwoot/contacts/WhatsAppContactInfo.js
108f5ce15e466f5d56daf5053b290306f43baad6c44c27aed1f31f3e3ea64277 5de5a24b1c0f7bad0d68fbffb017eec8e07706a42d61b8a8333fccf4e8bb27cf apps/chatwoot/di/DIContainer.js
83e967379d6c8c93217f831d38f5f019b95734357c334742e186d4329bd3339f d2d9b259aced5b0f76cdb1247e626929261527bb8d5e59f320a576eb1d83dc80 apps/chatwoot/dto/config.dto.js
f134da1e0d5a6153d997632876af48d038a4a2b0ee514129fdba101efe17d0ba 67856d5e3cbc58d1c0594ec2b7c8faed265ef9716dfb0f59ef939fbf28207dd1 apps/chatwoot/error/ChatWootErrorReporter.js
721a474ab3c04f3dae951e46aeab0f9d80d68d3243b7b2400db36fa78adbb25e 189d1fe8cc58dc4a864e58a9275e563bf755f61bffd45891ae117e706f309356 apps/chatwoot/i18n/locales/en-US.yaml
8417459d42b282b8cb1ae5c46931a6c9f33046e179bda8f67561b1296506f914 e6b9168e9f0d7d6584d24179ec57cd88ce13e9c7e9aa05fe7b92a5f8d53dd8fa apps/chatwoot/i18n/locales/pt-BR.yaml
397ebdd06e32b1bbcbcc4b73ac6808a3f064cd5916c2bd7368a54ffab9b4c17b 49c6144ddb22ccd37427e3ef66fee1a484e20bbc756368207fec901971c41ee1 apps/chatwoot/i18n/templates.js
9ac783284503d336cee683ea83d22439f2e0e49aef5b8a6c5282f6624c478383 857d2e1b4507ac3c231cefd9995efb9c450ee4fbfa03797bdeefcf2830cb6bcc apps/chatwoot/messages/to/chatwoot/AlbumMessage.js
7faabd7d7dfe5b7c157e40ecc5f7dfba2bc8a6ee6f46ffa265086854ce1019c4 62d2e9b13681db5006070570e84da2a0024b215cbdfcd6164e4877e638b9b439 apps/chatwoot/messages/to/chatwoot/HasMediaWithNoMediaMessage.js
cd0abb87ee084aee12e87be2551ff7f60544744c68f9307c88342dd507247b5e 56464c923d5d389f6ad2b519e57daca32bb1d40d228b3e51a93a0b533f9ec4d1 apps/chatwoot/messages/to/chatwoot/ListMessage.js
a62b52ebf98d44d251877753a182e99206591360d562cd71cf406abb4d9e3e48 33f21efda666401dfebf6a1f07867d0c8624727da6a46f92da1cdc65b90ace7c apps/chatwoot/messages/to/chatwoot/LocationMessage.js
b9c1f82e7f9a96b9790526d2301a2129eb5d49701a6c5945e778f686fd86b6ee 4402e7f440661754be5737e552f74d8f9a40381b0ef70671b126a6969894c338 apps/chatwoot/messages/to/chatwoot/MessageEdited.js
db1114a5f7c888b6a5ee641b8c1a1ed0d226410e20ad52c7382c66b8827b8a68 aaa4620e1b30a8e1cde5e638da1ec322673bf3300b3f05f65045b7666de88010 apps/chatwoot/messages/to/chatwoot/ShareContactMessage.js
02a90d7885675088b97cb046039f0f1f91ae8e7f79bdf6c9345c2b180184ae58 e8d01d63ddea50ef7065651d641d074608a99895026f90422d357e1a7776b46b apps/chatwoot/messages/to/chatwoot/TextMessage.js
3e6e76e57ed306dfb19b8056b4903877f786e77aa1c4c6c4df7897db73cab3c1 844f8e37190e4f9510bbdc5fa60684a2b9afe657ded7695d21787002b935a4c5 apps/chatwoot/messages/to/chatwoot/UnsupportedMessage.js
41b8cd5b444122e1b29fd2c3a73aee677f03ded6f67009006bdc9675659c8594 0e1d2b86ff98a068ec38133b63f155b4e16fa4ffde840ca3d602ff4f1d21e971 apps/chatwoot/services/ChatWootQueueService.js
a0d42f54af317c7b9aea696aca9fa36b712849f64e63fbb29ee7f1697c95c020 fce26385bbcde4409bc40fc4810dabe9c98349141832854b0520aebff18c4de4 apps/chatwoot/services/ChatWootWAHAQueueService.js
530102b3079f35cf7e1392ae1c431b01c67806344e7485751110c6c41f8b12ca 43e1b3d1dcd4e0484c084bbbb657586e7ecd152c937c9b91bd1a95689c7c66b5 apps/chatwoot/services/MessageStatusService.js
7dfa8e5ffc32f5e6a0ab27db49e212c3aadeaf94b72129cec8f5a78e8af304c9 2708380897fbbe73f2879bd09c20063caa0a8fc0093a020b8fb2809ad57fb43c apps/chatwoot/services/QueueManager.js
bd742b80ff13766a79196bbf6c79e5831d44f0296e9a0eb3317e8442bd728cd2 93366f695e1f27061b8f761f40ed190dc36c1006b60249346723259a06f02971 apps/chatwoot/services/QueueRegistry.js
d06ba6442d7c1cb836bdbf154fa7a1eb6eff13e637ab942b90440a2bb626e7b7 68f6d2cc0f3a0ab5949a964420ebc196df4892074fe7afb8586f57a498af7f49 apps/chatwoot/storage/ChatwootMessageRepository.js
71c05ef33b7e149274d3c5abacd12517daf1dff7e17e66ba56d0d7ecc3c4f6c7 305b7fcb99575039cd2b6e13179ddd68112fde7f42916c947c0cd790194b5e57 apps/chatwoot/storage/MessageMappingRepository.js
74df028e0951436d055d658be89112d3af64f6dbf822006ef046e53ae4ac0acc 07388c21b2ddfcb38c52b485b0f43ae57d1d0eccb195d46c76ab04ad7a0d2913 apps/chatwoot/storage/MessageMappingService.js
2edd16ed37f6c5964dad30b3ccfc3977b9f95320d64bfa182119ebc10243ec45 d2dc25f9c3178cbc33f0d4e14cf95e5da1d56ad900b4b0f2d78e25031f014085 apps/chatwoot/waha/engines.js
6db98c602655ff6381d2fe44b687fad5b72643c851ac45a222ba32b5e89cff38 ef45cf2565bae429b5b25cf8f6950396499e76bd26634b6e47e11be49cc34741 core/engines/gows/session.gows.core.js
8d3575634350a81733177e5af212c880de61409b87dbb1f3fee9523c61c58909 336ad8b7c61511590278604c9db5a5b2e79305fa302237f2dbdf814368b1f26d core/utils/PhoneJidNormalizer.js
c558d676f8652e20202b3bf0ab48a59b70312ee56081f53f7cf99ff5e819dc01 277f27742b222dcda412edc23e09b9278f2cb295bbdcbd6869c96e94c02d29d4 main.js
894a2d40227e711aa76d8e9c5d758febd4f9f7dab016aaeb2aefd5b3fc0edc62 0cbf509de5133b5459d163958bd055fae3a0a484847b592d36f815528ddeacd1 structures/environment.dto.js
853308109c1a7dbbe4798c943bd578016d93bcb2f5a7727e3b18374bf749b97d 83be1f3d8b2f8194da698afd8d782969ec93575e1bb2777f2b999e8099ed5c52 utils/bull/BaseWorkerHost.js
da2f270d1b5c0c5aa18d5ddde12698e2cd836cb300a98ca1f28a83d0eff8afa9 746440806b34282520672894f54da08ecdca89774ffea507b20d087f6afcab94 version.js
NEW 9356bc30ad025c88bf5fa86460bc6a290b277cf7d164465c8f1958caa96f03d1 apps/chatwoot/api/c2y.signature.js
NEW c9440d517c67120480a4caf47d078fe4362693b093a7de856a3ac6201e809fc8 apps/chatwoot/api/rawbody.js
NEW 5bba46cf9fa1540bcfd98d79addef0664209ce51a0b47650aee8a617823d4911 apps/chatwoot/consumers/inbox/c2y9.consumers.js
NEW a61f535a21fda3bbed2f4081bd957dc55b64b407438db4c9fee96915c75adcac apps/chatwoot/consumers/inbox/c2y9.engine.js
NEW c5f2d7e43eb5f1ede29938a422fa08a37177b1627f469e341a9db031fa2e5e1c apps/chatwoot/consumers/inbox/c2y9.events.js
NEW b64715ade0a0a136ea877b05b8e61c043fef80fadd075aa4c5cc8b2c990dfe25 apps/chatwoot/consumers/inbox/c2y9.history.js
NEW 5ad164eb05c7a0e202e3355077a8a95da00812459501931e6068aa0ee7bceaca apps/chatwoot/consumers/inbox/c2y_actions.js
NEW 93f5e89c4d30d5bc0660b7dcabafd079aa1640940a444c3f2cd18efd1f9f3d8f apps/chatwoot/consumers/waha/c2y7.js
NEW 4c1b15efeb1f810dec2fd54643f617237334e0134b34ba14c51a14c449b5f641 apps/chatwoot/consumers/waha/event.response.js
NEW fd72feabdc6afbed81c9eed56ee70085971bc24522c22acfa92b69db0c63252f apps/chatwoot/consumers/waha/poll.vote.js
NEW 69ff7af32e715c1234d8d0f6f81b0ec7cdf2d8112ca68abbb242a628a9a1fa2b apps/chatwoot/consumers/waha/read_on_device.js
NEW 650fda80ea27fe13817dfecef95691cbb781d79bf62109ba6b70e64c96357d83 apps/chatwoot/consumers/waha/view_once.unavailable.js
NEW 363e29479068dbf7993584d19e29d48c8b4750d6bafcfe178e19825ec5b763dc apps/chatwoot/contacts/c2y10.bot.js
NEW b6a3db7cdc83975140c496e968714b93c91e0c21976814236db204446772971b apps/chatwoot/messages/to/chatwoot/ListReply.js
NEW 47582d74883edf1862708346e513cffc9ad23c7e1b97100c1deeb031b79374a4 apps/chatwoot/messages/to/chatwoot/UnknownContentType.js
NEW 0277ee22bde52f042f63b76fdc433fce6244825587b0d0b8c8163f7d090f4c57 apps/chatwoot/messages/to/chatwoot/ViewOnceNotice.js
NEW 38370e5867d01087bbd3442dd3965c41b4b0cc6439b08b93f2cad3a60024e40a apps/chatwoot/messages/to/chatwoot/c2y10.business.js
NEW 28b4e56f787edd498836e896e5cce38a0b49161861c18752549900f56d4c2b5c apps/chatwoot/messages/to/chatwoot/c2y3.js
NEW c81af9f0fa253dd7802c790a6522183d6e76544cce2fcbb634a2717b43059768 apps/chatwoot/messages/to/chatwoot/c2y3.retry.js
NEW 4417c32f3180142213bff8538c4fa102d27f39d71e02e92a8065a28b59f34325 apps/chatwoot/messages/to/chatwoot/c2y8.options.js
NEW 40b25e2d5d73fa86e396c2af6dbf1ba0ac5adc7fc034eaf7b23726766fd55529 apps/chatwoot/messages/to/whatsapp/actions.js
NEW fe861eb58082bf9a993a9ea9a83ff06a16a86066b83867e489630e99c32a458a apps/chatwoot/messages/to/whatsapp/hints.js
NEW 5a2d42b790708336f2547b63e49a0c10b3c534f54b1942cfac361a2b378d88f4 apps/chatwoot/messages/to/whatsapp/media.js
NEW 640d45ab948407cabdb9d68337aa00ca61c1156cd9bbb23dc05dde4a8e8c2701 apps/chatwoot/messages/to/whatsapp/native.js
NEW a5bf3fbf5f539bd1844d8170a5ece21aa906f2023954d71817e74305d2b61251 core/engines/gows/c2y.deviceread.js
NEW c213fe7220cefa712693b1d2b0484a65bd70037f7860f43f2d5dadbb67914dfc core/engines/gows/c2y.revoke.js
NEW 11cbf501f3205f6e1e9e758afc9928f92b61a644875927297b5159e7e72d2622 core/engines/gows/c2y.viewonce.js
NEW dae78d175c7c8ddba94927dea83f605eda487e3cd675679a968c0fb6754bcc82 core/engines/gows/c2y7.failed.js
EOF
)

# The file and, for JS, its source map
with_map() {
  if [[ "$1" == *.js ]]; then printf '%s\n%s\n' "$1" "$1.map"; else printf '%s\n' "$1"; fi
}

# Copy one file out of a created (never started) container. Non-zero when the file is absent.
# usage: copy_from_container <container-id> <path-in-image> <local-dest>
copy_from_container() {
  mkdir -p "$(dirname "$3")"
  docker cp "$1:$2" "$3" >/dev/null 2>&1
}

new_container() {
  docker create --platform "$PLATFORM" --network none "$1" /bin/true
}

#
# 0. Inputs - fail closed
#
[[ -n "$BASE_IMAGE" ]] || fail "WAHA_C2Y_BASE is required (repo@sha256:<digest> or sha256:<image id>)" 2
if [[ "$BASE_IMAGE" != *@sha256:* && "$BASE_IMAGE" != sha256:* ]]; then
  fail "WAHA_C2Y_BASE must be pinned by digest or image ID, not a tag: $BASE_IMAGE" 2
fi
docker image inspect "$BASE_IMAGE" >/dev/null 2>&1 ||
  fail "refusing to pull implicitly: base image is not present locally: $BASE_IMAGE" 3
base_platform="$(docker image inspect "$BASE_IMAGE" --format '{{.Os}}/{{.Architecture}}')"
[[ "$base_platform" == "$PLATFORM" ]] || fail "base image platform is $base_platform, expected $PLATFORM" 3
base_id="$(docker image inspect "$BASE_IMAGE" --format '{{.Id}}')"
base_digests="$(docker image inspect "$BASE_IMAGE" --format '{{range .RepoDigests}}{{println .}}{{end}}')"
if [[ "$base_id" != "$EXPECTED_BASE_DIGEST" ]] && ! grep -qxF "devlikeapro/waha@$EXPECTED_BASE_DIGEST" <<< "$base_digests"; then
  fail "base is not devlikeapro/waha@$EXPECTED_BASE_DIGEST (gows-2026.11.1): id $base_id, digests: ${base_digests:-none}" 3
fi
# BuildKit can not use a bare image ID in FROM: pin a stable local tag to the same ID (kept, never pushed)
BASE_LOCAL="autonomia-waha-c2y-base:${base_id#sha256:}"
BASE_LOCAL="${BASE_LOCAL:0:43}"
docker tag "$BASE_IMAGE" "$BASE_LOCAL"
[[ "$(docker image inspect "$BASE_LOCAL" --format "{{.Id}}")" == "$base_id" ]] || fail "local base tag does not point to $base_id" 3
patch_sha="none"
[[ -f "$PATCH_FILE" ]] && patch_sha="$(sha "$PATCH_FILE")"

#
# 1. Base compatibility: the original JS in the base must be exactly the reviewed 2026.11.1 build
#
echo "[1/5] Checking base $BASE_IMAGE ($base_id), no code executed"
base_cid="$(new_container "$BASE_IMAGE")"
CONTAINERS+=("$base_cid")
while read -r before _after file; do
  [[ -n "$file" ]] || continue
  local_copy="$TMP/base/$file"
  if [[ "$before" == "NEW" ]]; then
    if copy_from_container "$base_cid" "/app/dist/$file" "$local_copy"; then
      fail "refusing overlay: /app/dist/$file already exists in the base (unknown layout)" 4
    fi
    continue
  fi
  copy_from_container "$base_cid" "/app/dist/$file" "$local_copy" || fail "base lacks /app/dist/$file" 4
  actual="$(sha "$local_copy")"
  [[ "$actual" == "$before" ]] || fail "refusing overlay: base differs at /app/dist/$file (got $actual)" 4
done <<< "$RUNTIME_FILES"
echo "      base matches WAHA $WAHA_TAG ($WAHA_SHA)"

#
# 2. Patched dist: pre-built dir, or the node builder (pinned node, exact commit, patch, frozen lockfile)
#
STAGE="$TMP/context/dist"
if [[ -n "$DIST_DIR" ]]; then
  echo "[2/5] Using pre-built dist $DIST_DIR"
  [[ -d "$DIST_DIR" ]] || fail "WAHA_C2Y_DIST_DIR is not a directory: $DIST_DIR" 2
  while read -r _before _after file; do
    [[ -n "$file" ]] || continue
    while read -r f; do
      [[ -f "$DIST_DIR/$f" ]] || fail "missing in dist: $f" 5
      mkdir -p "$(dirname "$STAGE/$f")"
      cp "$DIST_DIR/$f" "$STAGE/$f"
    done < <(with_map "$file")
  done <<< "$RUNTIME_FILES"
else
  echo "[2/5] Building patched dist (builder, not shipped)"
  [[ -f "$PATCH_FILE" ]] || fail "patch not found: $PATCH_FILE" 2
  docker image inspect "$NODE_IMAGE" >/dev/null 2>&1 ||
    fail "refusing to pull implicitly: builder node image is not present locally: $NODE_IMAGE" 3
  cp "$PATCH_FILE" "$TMP/c2y-rich.patch"
  cat > "$TMP/Dockerfile.builder" <<EOF
FROM $NODE_IMAGE
ENV PUPPETEER_SKIP_DOWNLOAD=True
RUN apt-get update && \\
    apt-get install -y --no-install-recommends git python3 build-essential ca-certificates && \\
    rm -rf /var/lib/apt/lists/*
RUN test "\$(node --version)" = "$NODE_VERSION"
WORKDIR /git
RUN git init -q && git remote add origin $WAHA_REPO && \\
    git fetch -q --depth 1 origin refs/tags/$WAHA_TAG && \\
    test "\$(git rev-parse 'FETCH_HEAD^{commit}')" = "$WAHA_SHA" && \\
    git checkout -q FETCH_HEAD
COPY c2y-rich.patch /tmp/c2y-rich.patch
RUN git apply --check /tmp/c2y-rich.patch && git apply /tmp/c2y-rich.patch
# yarn 4 (packageManager of the tag): --immutable is the --frozen-lockfile equivalent
RUN npm install -g corepack && corepack enable && yarn install --immutable
RUN yarn build && find ./dist -name "*.d.ts" -delete
EOF
  docker build --pull=false -q -f "$TMP/Dockerfile.builder" -t "$BUILDER_TAG" "$TMP" >/dev/null
  BUILT_BUILDER=1
  builder_cid="$(docker create --network none "$BUILDER_TAG" /bin/true)"
  CONTAINERS+=("$builder_cid")
  while read -r _before _after file; do
    [[ -n "$file" ]] || continue
    while read -r f; do
      copy_from_container "$builder_cid" "/git/dist/$f" "$STAGE/$f" || fail "builder did not produce dist/$f" 5
    done < <(with_map "$file")
  done <<< "$RUNTIME_FILES"
fi

# The patched dist must be byte-identical to the reviewed one
while read -r _before after file; do
  [[ -n "$file" ]] || continue
  actual="$(sha "$STAGE/$file")"
  [[ "$actual" == "$after" ]] || fail "patched dist differs from the reviewed hash at $file (got $actual)" 5
done <<< "$RUNTIME_FILES"
echo "      patched dist matches the reviewed hashes"

#
# 3. Overlay: only the changed files (JS + .map, locale YAML), nothing else (FROM, COPY, LABEL - no RUN)
#
# The stage holds exactly the listed files and their maps: one COPY of the directory = one layer.
# It adds and replaces files under /app/dist and removes nothing.
stage_count="$(cd "$STAGE" && find . -type f | wc -l | tr -d ' ')"
expected_count="$(while read -r _b _a file; do [[ -n "$file" ]] && with_map "$file"; done <<< "$RUNTIME_FILES" | wc -l | tr -d ' ')"
# 76 entries = 74 JS (each with its .map) + 2 YAML -> 150 files
[[ "$expected_count" == "$EXPECTED_STAGE_FILES" ]] || fail "hash table lists $expected_count files, expected $EXPECTED_STAGE_FILES" 5
[[ "$stage_count" == "$expected_count" ]] || fail "stage has $stage_count files, expected $expected_count" 5
echo "[3/5] Building overlay $IMAGE_TAG ($PLATFORM, no pull, $stage_count files in one layer)"
{
  echo "FROM $BASE_LOCAL"
  echo "COPY dist/ /app/dist/"
  echo "LABEL autonomia.base-digest=\"$BASE_SOURCE\" \\"
  echo "      autonomia.base-ref=\"$BASE_IMAGE\" \\"
  echo "      autonomia.base-image-id=\"$base_id\" \\"
  echo "      autonomia.waha-sha=\"$WAHA_SHA\" \\"
  echo "      autonomia.waha-tag=\"$WAHA_TAG\" \\"
  echo "      autonomia.patch=\"$PATCH_ID\" \\"
  echo "      autonomia.patch-sha256=\"$patch_sha\" \\"
  echo "      autonomia.issue=\"$ISSUE\""
} > "$TMP/context/Dockerfile"
docker buildx build --load --pull=false --platform "$PLATFORM" -q \
  -t "$IMAGE_TAG" "$TMP/context" >/dev/null

#
# 4. Verify inside the final image, without running it
#
echo "[4/5] Verifying the final image (docker create + docker cp)"
[[ "$(docker image inspect "$IMAGE_TAG" --format '{{.Os}}/{{.Architecture}}')" == "$PLATFORM" ]] ||
  fail "final image is not $PLATFORM" 5
base_layers="$(docker image inspect "$BASE_IMAGE" --format '{{len .RootFS.Layers}}')"
final_layers="$(docker image inspect "$IMAGE_TAG" --format '{{len .RootFS.Layers}}')"
[[ "$final_layers" == "$((base_layers + 1))" ]] ||
  fail "final image has $final_layers layers, expected $((base_layers + 1)) (base + one overlay layer)" 5
echo "      layers: $final_layers (base $base_layers + 1)"
final_cid="$(new_container "$IMAGE_TAG")"
CONTAINERS+=("$final_cid")
while read -r _before after file; do
  [[ -n "$file" ]] || continue
  local_copy="$TMP/final/$file"
  copy_from_container "$final_cid" "/app/dist/$file" "$local_copy" || fail "final image lacks /app/dist/$file" 5
  actual="$(sha "$local_copy")"
  [[ "$actual" == "$after" ]] || fail "final image differs at /app/dist/$file (got $actual)" 5
  echo "      $actual /app/dist/$file"
done <<< "$RUNTIME_FILES"

#
# 5. Isolated smoke: no network, no mounts, no WhatsApp session (needs a daemon that runs amd64)
#
daemon_arch="$(docker info --format '{{.Architecture}}')"
if [[ "$daemon_arch" != "x86_64" ]]; then
  [[ "$SKIP_SMOKE" == "1" ]] ||
    fail "docker daemon is $daemon_arch and can not run $PLATFORM; set WAHA_C2Y_SKIP_SMOKE=1 to leave the smoke to the canary" 6
  echo "[5/5] SMOKE NOT RUN by this script: daemon is $daemon_arch. Run it on an amd64 host (canary), or emulated by hand (README)."
else
  echo "[5/5] Isolated smoke (--network none, no mounts)"
  docker run -d --name "$SMOKE" --platform "$PLATFORM" --network none \
    -e WAHA_API_KEY="$SMOKE_KEY" "$IMAGE_TAG" >/dev/null
  [[ "$(docker inspect "$SMOKE" --format '{{.HostConfig.NetworkMode}}')" == "none" ]] || fail "smoke container has network" 6
  [[ "$(docker inspect "$SMOKE" --format '{{len .Mounts}}')" == "0" ]] || fail "smoke container has mounts" 6
  ok=0
  for _ in $(seq 1 60); do
    if docker exec "$SMOKE" sh -c "curl -fsS -H 'X-Api-Key: $SMOKE_KEY' http://127.0.0.1:3000/api/server/version > /tmp/version.json"; then
      ok=1
      break
    fi
    sleep 1
  done
  logs="$(docker logs "$SMOKE" 2>&1 || true)"
  [[ "$ok" == "1" ]] || { printf '%s\n' "$logs" | tail -50 >&2; fail "WAHA did not answer /api/server/version" 6; }
  version="$(docker exec "$SMOKE" cat /tmp/version.json)"
  [[ "$version" == *"\"version\":\"$WAHA_TAG\""* ]] || fail "unexpected WAHA version: $version" 7
  expected_ext='"autonomia":{"patch":"c2y-rich-11","rich_native":["options","location","contact","poll","link_button","event"],"list_reply":true,"poll_vote":true,"reactions":true,"edit":true,"media_as_media":true,"format":"c2y-1","event_response":true,"view_once_notice":true,"device_read":true,"history_import":true,"failed_reason":false}'
  [[ "$version" == *"$expected_ext"* ]] || fail "autonomia handshake missing in /api/server/version: $version" 7
  # Leak check: the api key and the header name must never reach the log
  if printf '%s\n' "$logs" | grep -qiE "x-api-key|$SMOKE_KEY"; then
    fail "smoke log contains the api key or its header" 8
  fi
  docker rm -f "$SMOKE" >/dev/null
fi

image_id="$(docker image inspect "$IMAGE_TAG" --format '{{.Id}}')"
if [[ -n "$OUT_DIR" ]]; then
  mkdir -p "$OUT_DIR"
  tarball="$OUT_DIR/$(echo "$IMAGE_TAG" | tr '/:' '__').tar"
  docker save -o "$tarball" "$IMAGE_TAG"
  (cd "$OUT_DIR" && sha256sum "$(basename "$tarball")" > "$(basename "$tarball").sha256")
  echo "      saved $tarball ($(wc -c < "$tarball" | tr -d ' ') bytes) sha256=$(sha "$tarball")"
fi
echo "OK image=$IMAGE_TAG id=$image_id base=$BASE_IMAGE waha=$WAHA_TAG/$WAHA_SHA patch=$PATCH_ID ($patch_sha)"
echo "Nothing was pushed or deployed. Deploy needs explicit approval and its own rollback plan."
