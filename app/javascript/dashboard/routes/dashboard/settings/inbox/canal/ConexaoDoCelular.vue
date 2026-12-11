<script setup>
// #3669 — a conexão do WhatsApp do celular na Visão geral do canal conectado. O que aconteceu e o passo para resolver já
// estão no cartão do topo; aqui fica o que a pessoa faz com o celular na mão: o QR Code ou o código para digitar, com a
// mesma lógica e os mesmos caminhos da jornada Conectar (ConexaoPorQr), e o "Pronto" com as conversas que faltaram.
// Em conserto não se resolve com o celular: o topo diz tudo, e aqui não repete.
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useStore } from 'dashboard/composables/store';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TrazerConversas from 'dashboard/components-next/conversa-canal/trazer-conversas/TrazerConversas.vue';
import { useConexaoPorQr } from '../settingsPage/useConexaoPorQr';
import ConexaoPorQr from '../canais/conectar/ConexaoPorQr.vue';
import { telaDaConexao } from '../canais/conectar/telaDaConexao';
import { ESTADOS } from '../canais/estadoDoCanal';

const props = defineProps({
  inbox: { type: Object, required: true },
  // O estado do canal, o mesmo do topo: só não repete aqui o que o topo já está dizendo.
  estado: { type: String, required: true },
});
// `problema`: a conexão está falando (pede o QR Code, o número certo, ou diz "Pronto"). A Visão geral não diz "Está
// funcionando" junto.
const emit = defineEmits(['problema']);
const store = useStore();

const conexao = useConexaoPorQr(props);
const {
  connected,
  wrongPhone,
  noAnswer,
  wasOut,
  neverSeenConnected,
  sawBan,
  switchedNumber,
  connectedNumber,
  inboxNumber,
  openConversations,
} = conexao;
const tela = computed(() => telaDaConexao(conexao));

// Escolhendo trazer as conversas, a tela fica na escolha mesmo se a conexão parar de responder (como na aba de antes).
const escolhendo = ref(false);
const conectado = computed(
  () =>
    (connected.value && !wrongPhone.value) ||
    (escolhendo.value && noAnswer.value)
);
// Em conserto é nosso: o topo diz, sem botão, e aqui não repete. Se o topo ainda não sabe (diz outra coisa), o aviso
// aparece aqui. O bloqueio aparece sempre: o "Ver o que fazer" do topo leva até ele (trocar de número, voltar ao antigo).
const NO_TOPO = { 'nosso-lado': ESTADOS.EM_CONSERTO };
const mostraConexao = computed(
  () => !conectado.value && NO_TOPO[tela.value] !== props.estado
);
// O "Pronto" de quem acabou de voltar já diz que funciona: "Está funcionando" também não aparece junto dele.
watch(
  () => mostraConexao.value || (conectado.value && wasOut.value),
  agora => emit('problema', agora),
  { immediate: true }
);
// Saiu da Visão geral ou foi para outro canal: o aviso deste celular não vale mais lá.
onBeforeUnmount(() => emit('problema', false));

// Voltou: o canal fica em dia, e o topo troca "Desconectado" por "Funcionando" sem recarregar a página. Só este canal:
// recarregar a lista inteira põe a tela em "carregando" e apaga o "Pronto". Se falhar, o topo se acerta na próxima vez
// que a lista chegar; o "Pronto" já está na tela.
watch(conectado, agora => {
  if (agora && wasOut.value)
    store.dispatch('inboxes/getItem', props.inbox.id).catch(() => {});
});

// O título diz com qual celular, antes do QR Code ou do código. Nos outros caminhos, o aviso já traz o próprio título.
const TITULOS = {
  qr: 'LER_QR',
  'qr-demorando': 'LER_QR',
  esperando: 'LER_QR',
  codigo: 'DIGITAR_CODIGO',
};
const titulo = computed(() => TITULOS[tela.value]);
</script>

<template>
  <TrazerConversas
    v-if="conectado"
    v-slot="{ adiou }"
    :inbox="inbox"
    :acabou-de-voltar="wasOut"
    na-aba
    @ver-conversas="openConversations"
    @escolhendo="escolhendo = $event"
  >
    <div
      v-if="wasOut && !adiou"
      data-conexao="pronto"
      class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-teal-3 text-n-teal-11"
        aria-hidden="true"
      >
        <span class="i-lucide-check size-4" />
      </span>
      <div class="flex flex-col items-start gap-3">
        <div class="flex flex-col gap-1">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            <template v-if="switchedNumber">
              {{
                $t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_OUTRO', {
                  numero: connectedNumber,
                })
              }}
            </template>
            <template v-else-if="sawBan">
              {{ $t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_TITULO') }}
            </template>
            <template v-else>
              {{ $t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO') }}
            </template>
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            <template v-if="switchedNumber">
              {{ $t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_OUTRO_AJUDA') }}
            </template>
            <template v-else-if="sawBan">
              {{ $t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO') }}
            </template>
            <template v-else>
              {{
                neverSeenConnected
                  ? $t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO_PRIMEIRA')
                  : $t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO_AJUDA')
              }}
            </template>
          </p>
        </div>
        <NextButton
          class="min-h-11"
          :label="$t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VER_CONVERSAS')"
          @click="openConversations"
        />
      </div>
    </div>
  </TrazerConversas>

  <ConexaoPorQr
    v-else-if="mostraConexao"
    data-conexao-do-celular
    :inbox="inbox"
    :conexao="conexao"
    :pode-apagar="false"
  >
    <template v-if="titulo" #topo>
      <header class="flex flex-col gap-1">
        <h3 class="m-0 text-xl font-semibold text-n-slate-12">
          <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
          {{
            $t(`CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.${titulo}`, {
              numero: inboxNumber,
            })
          }}
        </h3>
        <p class="m-0 text-base text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.CONTINUAM_AQUI') }}
        </p>
      </header>
    </template>
  </ConexaoPorQr>
</template>
