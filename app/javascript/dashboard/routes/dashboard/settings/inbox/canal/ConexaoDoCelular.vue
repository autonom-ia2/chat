<script setup>
// #3669 — a conexão do WhatsApp do celular na Visão geral do canal conectado. O que aconteceu e o passo para resolver já
// estão no cartão do topo; aqui fica o que a pessoa faz com o celular na mão: o QR Code ou o código para digitar, com a
// mesma lógica e os mesmos caminhos da jornada Conectar (ConexaoPorQr), e o "Pronto" com as conversas que faltaram.
// Em conserto não se resolve com o celular: o topo diz o que acontece, e aqui fica o que fazer enquanto isso.
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue';
import { useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TrazerConversas from 'dashboard/components-next/conversa-canal/trazer-conversas/TrazerConversas.vue';
import { useConexaoPorQr } from '../settingsPage/useConexaoPorQr';
import ConexaoPorQr from '../canais/conectar/ConexaoPorQr.vue';
import PedirAjudaAEquipe from '../canais/conectar/PedirAjudaAEquipe.vue';
import { telaDaConexao } from '../canais/conectar/telaDaConexao';
import { ESTADOS } from '../canais/estadoDoCanal';
import { useVoltaDeQuemVeioDoAgente } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useVoltaAoAgente';
import {
  soDigitosDoTelefone,
  telefoneComBandeira,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

const props = defineProps({
  inbox: { type: Object, required: true },
  // O estado do canal, o mesmo do topo: só não repete aqui o que o topo já está dizendo.
  estado: { type: String, required: true },
});
// `problema`: a conexão está falando (pede o QR Code, o número certo, ou diz "Pronto"). A Visão geral não diz "Está
// funcionando" junto. `outroNumero`: o celular conectado é de outro número, e o topo diz isso no lugar de "Funcionando".
// `mostrar`: a tela desce até aqui, como no "Conectar de novo" do topo.
const emit = defineEmits(['problema', 'outroNumero', 'mostrar']);
const store = useStore();
const router = useRouter();
// #4147: quem veio do agente só para conectar volta a ele por aqui. As conversas que faltaram ficam embaixo, sem o convite na frente.
const voltaAoAgente = useVoltaDeQuemVeioDoAgente();

const conexao = useConexaoPorQr(props);
const {
  status,
  problem,
  lostAccess,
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
  qrDataUrl,
} = conexao;
const tela = computed(() => telaDaConexao(conexao));
// O número como o topo escreve, sem o DDI: (11) 90000-0000. Quem compara os números para pegar o celular certo não vê
// dois formatos na mesma tela.
const comoNoTopo = numero =>
  numero
    ? telefoneComBandeira(`+${soDigitosDoTelefone(numero)}`).numero
    : numero;
// Antes da primeira resposta a conexão ainda não sabe nada: um canal que funciona não pisca "Leia o QR Code".
const respondeu = computed(
  () =>
    status.value !== 'unknown' ||
    noAnswer.value ||
    Boolean(problem.value) ||
    lostAccess.value
);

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
  () =>
    respondeu.value && !conectado.value && NO_TOPO[tela.value] !== props.estado
);
// Em conserto, no lugar da conexão: o que fazer enquanto isso e a quem pedir se demorar.
const emConserto = computed(
  () => tela.value === 'nosso-lado' && props.estado === ESTADOS.EM_CONSERTO
);
// O "Pronto" de quem acabou de voltar já diz que funciona: "Está funcionando" também não aparece junto dele.
watch(
  () =>
    mostraConexao.value ||
    emConserto.value ||
    (conectado.value && wasOut.value),
  agora => emit('problema', agora),
  { immediate: true }
);
watch(
  () => tela.value === 'outro-numero',
  agora => emit('outroNumero', agora),
  { immediate: true }
);

// #4147: quem veio do agente já tocou em "Conectar o WhatsApp": a tela abre aqui, sem pedir o mesmo toque. E desce de novo quando o
// QR Code chega: o cartão cresce, e um código cortado o celular não lê.
if (voltaAoAgente)
  [mostraConexao, qrDataUrl].forEach(chegou =>
    watch(
      chegou,
      async () => {
        await nextTick();
        emit('mostrar');
      },
      { once: true }
    )
  );

// O topo lê o canal da lista; a conexão é ao vivo. Quando os dois discordam (voltou, caiu, outra pessoa conectou antes
// de a tela abrir), o canal é lido de novo, e o topo se acerta sem recarregar a página. Só este canal: recarregar a
// lista inteira põe a tela em "carregando" e apaga o "Pronto". O servidor pode demorar uns segundos para saber: três
// tentativas, com 10 segundos entre elas; depois disso, o topo se acerta na próxima vez que a lista chegar.
const FORA = ['awaiting_scan', 'banned', 'engine_issue'];
const foraNoTopo = computed(
  () => ![ESTADOS.FUNCIONANDO, ESTADOS.PEDE_LOGIN].includes(props.estado)
);
const discorda = computed(() => {
  if (!respondeu.value) return false;
  if (connected.value && !wrongPhone.value) return foraNoTopo.value;
  return FORA.includes(status.value) && !foraNoTopo.value;
});
let tentativa = null;
const lerDeNovo = (vezes = 1) => {
  store.dispatch('inboxes/getItem', props.inbox.id).catch(() => {});
  if (vezes < 3)
    tentativa = setTimeout(() => {
      if (discorda.value) lerDeNovo(vezes + 1);
    }, 10000);
};
watch(
  discorda,
  agora => {
    clearTimeout(tentativa);
    if (agora) lerDeNovo();
  },
  { immediate: true }
);

// Saiu da Visão geral ou foi para outro canal: o aviso deste celular não vale mais lá.
onBeforeUnmount(() => {
  clearTimeout(tentativa);
  emit('problema', false);
  emit('outroNumero', false);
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
    :acabou-de-voltar="wasOut && !voltaAoAgente"
    :discreta="Boolean(voltaAoAgente)"
    na-aba
    @ver-conversas="openConversations"
    @escolhendo="escolhendo = $event"
  >
    <div
      v-if="wasOut && !adiou"
      data-conexao="pronto"
      class="[&:not(:last-child)]:mb-4 lg:[&:not(:last-child)]:mb-6 flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-teal-3 text-n-teal-11"
        aria-hidden="true"
      >
        <span class="i-lucide-check size-4" />
      </span>
      <div class="flex flex-col items-start flex-1 min-w-0 gap-3">
        <div class="flex flex-col gap-1">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            <template v-if="switchedNumber">
              {{
                $t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_OUTRO', {
                  numero: comoNoTopo(connectedNumber),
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
            <template v-else-if="voltaAoAgente">
              {{ voltaAoAgente.conectou }}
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
        <div
          class="flex gap-3"
          :class="{ 'flex-col w-full sm:flex-row sm:w-auto': voltaAoAgente }"
        >
          <NextButton
            v-if="voltaAoAgente"
            data-voltar-ao-agente
            class="min-h-11"
            :label="voltaAoAgente.rotulo"
            @click="router.push(voltaAoAgente.rota)"
          />
          <NextButton
            class="min-h-11"
            :variant="voltaAoAgente ? 'outline' : 'solid'"
            :color="voltaAoAgente ? 'slate' : 'blue'"
            :label="$t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VER_CONVERSAS')"
            @click="openConversations"
          />
        </div>
      </div>
    </div>
  </TrazerConversas>

  <ConexaoPorQr
    v-else-if="mostraConexao"
    data-conexao-do-celular
    :inbox="inbox"
    :conexao="conexao"
    :pode-apagar="false"
    :formato-do-numero="comoNoTopo"
  >
    <template v-if="titulo" #topo>
      <header class="flex flex-col gap-1">
        <h3 class="m-0 text-xl font-semibold text-n-slate-12">
          <!-- No celular, quem está com o próprio celular na mão não lê QR Code: conecta por ele ou pelo código. -->
          <template v-if="titulo === 'LER_QR'">
            <span class="md:hidden">
              {{
                $t('CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.CONECTAR_DE_NOVO', {
                  numero: comoNoTopo(inboxNumber),
                })
              }}
            </span>
            <span class="hidden md:inline">
              {{
                $t('CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.LER_QR', {
                  numero: comoNoTopo(inboxNumber),
                })
              }}
            </span>
          </template>
          <template v-else>
            {{
              $t('CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.DIGITAR_CODIGO', {
                numero: comoNoTopo(inboxNumber),
              })
            }}
          </template>
        </h3>
        <p class="m-0 text-base text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.CONTINUAM_AQUI') }}
        </p>
      </header>
    </template>
  </ConexaoPorQr>

  <div
    v-else-if="emConserto"
    data-conexao="em-conserto"
    class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
  >
    <span
      class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-amber-3 text-n-amber-11"
      aria-hidden="true"
    >
      <span class="i-lucide-smartphone size-4" />
    </span>
    <div class="flex flex-col items-start gap-3">
      <p class="m-0 text-base text-n-slate-12">
        {{ $t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.CELULAR') }}
      </p>
      <PedirAjudaAEquipe
        discreto
        motivo="NAO_CONECTA"
        :caixa="inbox"
        :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.CONEXAO.DEMORANDO')"
      />
    </div>
  </div>
</template>
