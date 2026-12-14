<script setup>
// Faixa no topo da lista quando ela mostra uma caixa WAHA comum cujo WhatsApp parou (#1941, item 5): diz desde quando, o
// que fazer enquanto isso e como reconectar, ou a quem pedir (#3326). Na lista geral, uma faixa curta por caixa.
import { computed } from 'vue';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import {
  getUserPermissions,
  hasPermissions,
} from 'dashboard/helper/permissionsHelper';
import { usePodeAbrir } from 'dashboard/components-next/sidebar/fork/usePodeAbrir';
import { useFusoDaConta } from 'dashboard/components-next/CampaignResult/quandoNaConta';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import CaixasForaDoAr from './CaixasForaDoAr.vue';
import { desdeQuando } from './desdeQuando';
import { quandoVolta } from './quandoVolta';
import { useAgora } from '../useAgora';
import { useEstadoDaConexao } from './useEstadoDaConexao';
import { semDataDeQueda } from './useWhatsappCaido';

const props = defineProps({
  caixa: { type: Object, default: null },
});

const { t, locale } = useI18n();
const router = useRouter();
const { mostrar, caminho, nomes, estado, bloqueadoAte } = useEstadoDaConexao(
  () => props.caixa
);
const bloqueada = computed(() => estado.value === 'banned');
const nossoLado = computed(() => estado.value === 'engine_issue');
const preparando = computed(() => estado.value === 'preparing');
const agora = useAgora();
const fuso = useFusoDaConta();
const volta = computed(() =>
  quandoVolta(bloqueadoAte.value, {
    fuso: fuso.value,
    locale: locale?.value,
    t,
    agora: agora.value * 1000,
  })
);
// O prazo que o WhatsApp deu já passou e ele ainda não liberou.
const venceu = computed(
  () => Boolean(bloqueadoAte.value) && bloqueadoAte.value <= agora.value
);
const tituloDoBloqueio = computed(() =>
  volta.value && !venceu.value
    ? t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.TITULO_ATE', { quando: volta.value })
    : t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.TITULO')
);
const detalheDoBloqueio = computed(() => {
  if (venceu.value)
    return t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.FAIXA.CONFERINDO');
  return volta.value ? '' : t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.SEM_PRAZO');
});

const usuario = useMapGetter('getCurrentUser');
const idDaConta = useMapGetter('getCurrentAccountId');
const { podeAbrir } = usePodeAbrir();

const abaDeConexao = computed(() => ({
  name: 'settings_inbox_show',
  params: {
    accountId: idDaConta.value,
    inboxId: props.caixa.id,
    tab: 'connection',
  },
}));

// A aba de conexão pede gerenciar a caixa (o servidor confere `update?`), e a rota das configurações precisa abrir (flag e
// permissão dela).
const gerencia = computed(() =>
  hasPermissions(
    ['administrator', 'inbox_manage'],
    getUserPermissions(usuario.value, idDaConta.value)
  )
);

// Quem recebeu a caixa por convite e o membro dela reconectam na tela própria. O servidor diz quem pode.
const destino = computed(() => {
  if (gerencia.value)
    return podeAbrir(abaDeConexao.value) ? abaDeConexao.value : null;
  if (!['convite', 'membro'].includes(caminho.value)) return null;
  return {
    name: 'autonomia_invite_connection',
    params: { accountId: idDaConta.value, inboxId: props.caixa.id },
  };
});

const semData = computed(() => semDataDeQueda(props.caixa));
const desde = computed(() =>
  desdeQuando(props.caixa?.waha_desconectada_desde, {
    fuso: fuso.value,
    locale: locale?.value,
    t,
  })
);
const aQuemPedir = computed(() =>
  nomes.value.length
    ? t('CONVERSA_CANAL.WHATSAPP_CAIU.FAIXA.PECA_PARA', {
        nomes: nomes.value.join(t('CONVERSA_CANAL.WHATSAPP_CAIU.FAIXA.OU')),
      })
    : t('CONVERSA_CANAL.FAIXA_WHATSAPP.PECA_AO_ADMIN')
);

const reconectar = () => router.push(destino.value);
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <CaixasForaDoAr v-if="!caixa?.id" />
  <div
    v-else-if="mostrar && bloqueada"
    class="px-3 pb-2"
    data-faixa="whatsapp-bloqueado"
  >
    <Banner color="ruby">
      <div class="flex flex-col gap-2 py-1">
        <div>
          <p class="mb-0 font-medium text-n-slate-12">
            {{ tituloDoBloqueio }}
          </p>
          <p v-if="detalheDoBloqueio" class="mb-0 text-n-slate-12">
            {{ detalheDoBloqueio }}
          </p>
        </div>
        <p class="mb-0 text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.FAIXA.ATE_LA') }}
        </p>
        <Button
          v-if="destino"
          :label="t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.FAIXA.VER')"
          class="self-start min-h-11"
          @click="reconectar"
        />
      </div>
    </Banner>
  </div>
  <div
    v-else-if="mostrar && nossoLado"
    class="px-3 pb-2"
    data-faixa="whatsapp-nosso-lado"
  >
    <Banner color="amber">
      <div class="flex flex-col gap-2 py-1">
        <p class="mb-0 font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.TITULO') }}
        </p>
        <p class="mb-0 text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.FAIXA_AJUDA') }}
        </p>
        <p class="mb-0 text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.CELULAR') }}
        </p>
      </div>
    </Banner>
  </div>
  <div
    v-else-if="mostrar && preparando"
    class="px-3 pb-2"
    data-faixa="whatsapp-preparando"
  >
    <Banner color="amber">
      <div class="flex flex-col gap-2 py-1">
        <p class="mb-0 font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_PREPARANDO.TITULO') }}
        </p>
        <p class="mb-0 text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_PREPARANDO.AJUDA') }}
        </p>
        <p class="mb-0 text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.CELULAR') }}
        </p>
      </div>
    </Banner>
  </div>
  <div v-else-if="mostrar" class="px-3 pb-2" data-faixa="whatsapp-desconectado">
    <Banner color="ruby">
      <div class="flex flex-col gap-2 py-1">
        <div>
          <p class="mb-0 font-medium text-n-slate-12">
            {{
              semData
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.NAO_CONECTADO')
                : t('CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO')
            }}
          </p>
          <p v-if="desde" class="mb-0 text-n-slate-12">{{ desde }}</p>
        </div>
        <p class="mb-0 text-n-slate-12">
          {{
            semData
              ? t('CONVERSA_CANAL.WHATSAPP_CAIU.FAIXA.ATE_CONECTAR')
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.FAIXA.ATE_RECONECTAR')
          }}
        </p>
        <Button
          v-if="destino"
          :label="
            semData
              ? t('CONVERSA_CANAL.WHATSAPP_CAIU.FAIXA.CONECTAR')
              : t('CONVERSA_CANAL.FAIXA_WHATSAPP.RECONECTAR')
          "
          class="self-start min-h-11"
          @click="reconectar"
        />
        <p v-else class="mb-0 font-medium text-n-slate-12">{{ aQuemPedir }}</p>
      </div>
    </Banner>
  </div>
</template>
