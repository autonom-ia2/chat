<script setup>
// A conexão do WhatsApp para quem não gerencia caixas: quem recebeu a caixa por convite e, com a caixa no endereço, o membro
// que a reconecta (#3326). A tela é a mesma de quem gerencia; muda a API, e o servidor decide quem pode.
import {
  computed,
  onBeforeUnmount,
  onMounted,
  ref,
  shallowRef,
  watch,
} from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import {
  getUserPermissions,
  hasPermissions,
} from 'dashboard/helper/permissionsHelper';
import Button from 'dashboard/components-next/button/Button.vue';
import InviteConnectionAPI from 'dashboard/api/autonomia/inviteConnection';
import WahaMemberConnectionAPI from 'dashboard/api/wahaMemberConnection';
import ConnectionPage from 'dashboard/routes/dashboard/settings/inbox/settingsPage/ConnectionPage.vue';
import PedirAjudaAEquipe from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/PedirAjudaAEquipe.vue';

const TENTAR_DE_NOVO = 3000;
const RECUSAS = [401, 403, 404];

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const caixaDaLoja = useMapGetter('inboxes/getInbox');
const usuario = useMapGetter('getCurrentUser');
const idDaConta = useMapGetter('getCurrentAccountId');

const id = ref(null);
const doConvite = ref(null);
const api = shallowRef(null);
const carregando = ref(true);
const semResposta = ref(false);
let relogio = null;
// Muda quando a pessoa troca de caixa ou sai: a resposta que chegar depois não vale mais.
let rodada = 0;

// O nome e o número vêm da lista de caixas; o convite traz o nome antes de ela carregar.
const caixa = computed(() => ({
  ...doConvite.value,
  ...caixaDaLoja.value(id.value),
}));

// #3731: o pedido de ajuda diz de qual caixa é, quando a rota já traz (o convite só sabe depois de responder).
const caixaDoPedido = computed(() => {
  const inboxId = Number(route.params.inboxId);
  return inboxId ? { id: inboxId, name: caixa.value.name || '' } : null;
});

const recusada = erro => RECUSAS.includes(erro?.response?.status);

const peloConvite = async () => {
  const { data } = await InviteConnectionAPI.show();
  return data.inbox
    ? { inbox: data.inbox, id: data.inbox.id, api: InviteConnectionAPI }
    : {};
};

// A caixa do endereço pode ser a do convite desta pessoa ou uma de que ela é membro.
const pelaCaixa = async inboxId => {
  try {
    const { data } = await InviteConnectionAPI.connection(inboxId);
    return { inbox: data.inbox, id: inboxId, api: InviteConnectionAPI };
  } catch (erro) {
    if (!recusada(erro)) throw erro;
    await WahaMemberConnectionAPI.connection(inboxId);
    return { id: inboxId, api: WahaMemberConnectionAPI };
  }
};

// Quem gerencia as caixas reconecta na aba de conexão da caixa. Se um link o trouxe para cá, ele segue para lá.
const irParaACaixa = () => {
  const gerencia = hasPermissions(
    ['administrator', 'inbox_manage'],
    getUserPermissions(usuario.value, idDaConta.value)
  );
  if (!gerencia) return false;
  const { accountId, inboxId } = route.params;
  router.replace(
    inboxId
      ? {
          name: 'settings_inbox_show',
          params: { accountId, inboxId, tab: 'connection' },
        }
      : { name: 'settings_inbox_list', params: { accountId } }
  );
  return true;
};

const carregar = async daRodada => {
  try {
    const inboxId = Number(route.params.inboxId);
    const achada = await (inboxId ? pelaCaixa(inboxId) : peloConvite());
    if (daRodada !== rodada) return;
    if (!achada.api && irParaACaixa()) return;
    doConvite.value = achada.inbox ?? null;
    id.value = achada.id ?? null;
    api.value = achada.api ?? null;
    semResposta.value = false;
    carregando.value = false;
  } catch (erro) {
    if (daRodada !== rodada) return;
    if (recusada(erro)) {
      if (irParaACaixa()) return;
      carregando.value = false;
      return;
    }
    semResposta.value = true;
    relogio = setTimeout(() => carregar(daRodada), TENTAR_DE_NOVO);
  }
};

const voltar = () => {
  const { accountId } = route.params;
  router.push(
    id.value
      ? { name: 'inbox_dashboard', params: { accountId, inbox_id: id.value } }
      : { name: 'home', params: { accountId } }
  );
};

const parar = () => {
  clearTimeout(relogio);
  rodada += 1;
};

const recomecar = () => {
  parar();
  api.value = null;
  id.value = null;
  carregando.value = true;
  semResposta.value = false;
  carregar(rodada);
};

onMounted(recomecar);
// O item do perfil e o endereço de outra caixa abrem esta mesma tela.
watch(() => route.params.inboxId, recomecar);
onBeforeUnmount(parar);
</script>

<template>
  <main class="w-full max-w-4xl px-6 py-6 mx-auto overflow-y-auto">
    <Button
      :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VOLTAR')"
      icon="i-lucide-chevron-left"
      variant="ghost"
      color="slate"
      class="mb-3 -ms-3 min-h-11"
      @click="voltar"
    />
    <h1 class="mb-1 text-2xl font-semibold text-n-slate-12">
      {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.TITULO') }}
    </h1>

    <div
      v-if="carregando"
      class="flex flex-col items-center justify-center h-48 gap-3 mt-6 text-center border rounded-xl border-n-weak bg-n-solid-1"
    >
      <span
        class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-6 text-n-slate-10"
      />
      <p class="max-w-md px-4 mb-0 text-sm text-n-slate-12">
        {{
          semResposta
            ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_RESPOSTA_AJUDA')
            : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VERIFICANDO')
        }}
      </p>
      <PedirAjudaAEquipe
        v-if="semResposta"
        discreto
        motivo="CONEXAO_SEM_RESPOSTA"
        :caixa="caixaDoPedido"
        :linhas="caixaDoPedido ? null : []"
      />
    </div>

    <p
      v-else-if="!api || !caixa.name"
      class="p-5 mt-6 mb-0 text-sm border rounded-xl border-n-weak bg-n-solid-1 text-n-slate-12"
    >
      {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NENHUMA_CAIXA') }}
    </p>

    <template v-else>
      <p class="mb-0 text-sm text-n-slate-11">
        {{
          t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CAIXA', { caixa: caixa.name })
        }}
      </p>
      <ConnectionPage :key="id" :inbox="caixa" :api="api" />
    </template>
  </main>
</template>
