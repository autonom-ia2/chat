<script setup>
// #3651 — Conectar, parte 2: o QR Code (ou o código para digitar) dentro da jornada, com saída em cada caminho que não
// conecta. A lógica é a mesma da aba Conexão (settingsPage/useConexaoPorQr): o QR Code se renova sozinho, a tela tenta de
// novo sozinha e sabe por que não conectou. Aqui muda o desenho, a palavra (canal) e o fim: quando o celular lê, a tela
// avança sozinha para "Quem atende"; quem não pode ler agora segue a jornada e lê depois.
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import BloqueioDoWhatsapp from 'dashboard/components-next/conversa-canal/faixa-whatsapp/BloqueioDoWhatsapp.vue';
import { useConexaoPorQr } from '../../settingsPage/useConexaoPorQr';
import NumeroComBandeira from '../NumeroComBandeira.vue';
import { nomeEEndereco } from '../estadoDoCanal';
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import PedirAjudaAEquipe from './PedirAjudaAEquipe.vue';
import { ROTAS, rotaDoPasso } from './jornada';

const props = defineProps({
  // O canal. Com o nome `inbox`, como a conexão espera.
  inbox: { type: Object, required: true },
});
// `apagar`: quem digitou o número errado apaga o canal vazio. Quem abre o diálogo é a rota (ConectarPeloQr), que continua
// na tela depois de o canal sair da lista.
const emit = defineEmits(['apagar']);

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.QR.${chave}`, valores);

const {
  status,
  connectedNumber,
  inboxNumber,
  isExpired,
  isStopped,
  isBlocked,
  isFinishing,
  lostAccess,
  connected,
  wrongPhone,
  problem,
  isReconnecting,
  noAnswer,
  ban,
  canChangeNumber,
  askNames,
  otherPerson,
  blockReason,
  otherInbox,
  canOpenOther,
  isShowingCode,
  pairingCode,
  askingCode,
  showCode,
  isQrLate,
  canUseCode,
  stuckAlone,
  stalled,
  codeFailed,
  qrDataUrl,
  otherNumber,
  sameNumber,
  timeLeft,
  tapReconnect,
  connectOtherNumber,
  connectSameNumber,
  cancelChoice,
  requestCode,
  openOther,
  tryAgainBlocked,
} = useConexaoPorQr(props);

// Uma tela por vez, na mesma ordem de decisão da aba Conexão.
const tela = computed(() => {
  if (lostAccess.value) return 'sem-acesso';
  if (connected.value) return wrongPhone.value ? 'outro-numero' : 'conectou';
  if (ban.value) return 'bloqueado';
  if (status.value === 'engine_issue') return 'nosso-lado';
  if (status.value === 'preparing') return 'preparando';
  if (otherPerson.value !== null) return 'outra-pessoa';
  if (problem.value === 'engine') return 'sistema-fora';
  if (problem.value === 'failed') return 'nao-deu';
  if (isExpired.value && wrongPhone.value) return 'celular-errado';
  if (isExpired.value) return isStopped.value ? 'nao-conectado' : 'venceu';
  if (isBlocked.value) return 'preso';
  if (noAnswer.value) return 'sem-resposta';
  if (isShowingCode.value && status.value === 'awaiting_scan') return 'codigo';
  if (
    (isQrLate.value && canUseCode.value) ||
    (stuckAlone.value && !canUseCode.value)
  )
    return 'qr-demorando';
  if (!qrDataUrl.value || isFinishing.value) return 'esperando';
  return 'qr';
});

// O título do topo diz o mesmo que o miolo: quem já conectou, foi bloqueado ou perdeu o canal não lê "Vamos conectar".
const TITULOS = {
  conectou: 'TITULO_CONECTOU',
  codigo: 'TITULO_CODIGO',
  preparando: 'TITULO_PREPARANDO',
  'outro-numero': 'TITULO_OUTRO_CONECTOU',
  bloqueado: 'TITULO_BLOQUEADO',
  'sem-acesso': 'TITULO_SEM_ACESSO',
};
// "Leia o QR Code" só com o QR Code na tela; nos outros estados o topo não manda ler o que não está lá.
const titulo = computed(() => {
  if (TITULOS[tela.value]) return tk(TITULOS[tela.value]);
  if (tela.value === 'qr')
    return otherNumber.value ? tk('TITULO_OUTRO_NUMERO') : tk('TITULO');
  return tk('TITULO_GERAL');
});

const canal = computed(() => nomeEEndereco(props.inbox));

const quemAtende = computed(() => rotaDoPasso(route, ROTAS.QUEM));
const listaDeCanais = computed(() => ({
  name: 'settings_inbox_list',
  params: { accountId: route.params.accountId },
}));

// O celular leu: a lista de canais fica em dia (o selo "Falta conectar" sai) e a jornada segue sozinha. Quem saiu da
// tela enquanto a lista chegava não é puxado de volta.
let naTela = true;
onBeforeUnmount(() => {
  naTela = false;
});
watch(
  tela,
  async agora => {
    if (agora !== 'conectou') return;
    const destino = quemAtende.value;
    await store.dispatch('inboxes/get');
    if (naTela) router.replace(destino);
  },
  { immediate: true }
);

const passosDoQr = computed(() => {
  let primeiro = tk('PASSO_1_SEM_NUMERO');
  if (otherNumber.value) primeiro = tk('PASSO_1_OUTRO');
  else if (inboxNumber.value)
    primeiro = tk('PASSO_1', { numero: inboxNumber.value });
  return [primeiro, tk('PASSO_2'), tk('PASSO_3')];
});
const passosDoCodigo = computed(() => [
  inboxNumber.value
    ? tk('CODIGO.PASSO_1', { numero: inboxNumber.value })
    : tk('CODIGO.PASSO_1_SEM_NUMERO'),
  tk('CODIGO.PASSO_2'),
  tk('CODIGO.PASSO_3'),
]);
const podeUsarCodigo = computed(() => canUseCode.value && !codeFailed.value);

// O que a tela de espera diz: conferindo, terminando de conectar (o celular já leu) ou preparando o QR Code.
const espera = computed(() => {
  if (status.value === 'unknown') return { titulo: tk('VERIFICANDO') };
  const chave = isFinishing.value ? 'CONECTANDO' : 'PREPARANDO_QR';
  return {
    titulo: tk(`${chave}.TITULO`),
    texto: stalled.value ? tk(`${chave}.DEMORA`) : tk(`${chave}.TEXTO`),
  };
});

// Quem ainda pode ler o QR Code vê, no pé, as duas saídas de quem não vai ler agora. O QR Code que venceu e o celular
// errado entram: quem deixou vencer pode estar sem o celular, e quem viu "celular errado" pode ter digitado outro número.
const COM_RODAPE = [
  'qr',
  'codigo',
  'esperando',
  'qr-demorando',
  'nao-conectado',
  'venceu',
  'celular-errado',
  'preso',
];
// O número já é de outro canal desta conta: o próprio aviso traz as saídas (abrir o outro, apagar este).
const presoEmOutroCanal = computed(
  () =>
    tela.value === 'preso' &&
    blockReason.value === 'same_account' &&
    Boolean(otherInbox.value)
);
const mostraRodape = computed(
  () =>
    COM_RODAPE.includes(tela.value) &&
    !isFinishing.value &&
    !presoEmOutroCanal.value
);

// O bloqueio com prazo que ainda não acabou: a jornada segue, e este é o botão principal. Sem prazo, o principal é
// "conectar outro número", dentro do aviso.
const bloqueioComPrazo = computed(
  () => Boolean(ban.value?.until) && ban.value.until * 1000 > Date.now()
);

// Quem digita o código no mesmo celular troca de aplicativo: copiar evita decorar.
const copiou = ref(false);
const copiarCodigo = async () => {
  try {
    await copyTextToClipboard(pairingCode.value);
    copiou.value = true;
  } catch {
    copiou.value = false;
  }
};
watch(pairingCode, () => {
  copiou.value = false;
});
</script>

<template>
  <MolduraDaJornada
    :passo="1"
    :titulo="titulo"
    :sem-trilho="tela === 'sem-acesso'"
  >
    <template v-if="tela !== 'sem-acesso'" #apoio>
      <p data-canal-da-jornada>
        {{
          $t('CANAIS_DE_ATENDIMENTO.CONECTAR.APOIO_CANAL', { nome: canal.nome })
        }}
        <template v-if="canal.endereco">
          <span aria-hidden="true" class="mx-1 before:content-['·']" />
          <NumeroComBandeira :texto="canal.endereco" />
        </template>
      </p>
    </template>

    <section
      data-tela-do-qr
      :data-tela="tela"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <!-- O acesso ao canal acabou com a tela aberta (apagaram o canal, ou tiraram a pessoa dele). -->
      <AvisoDaJornada
        v-if="tela === 'sem-acesso'"
        alerta
        icone="i-lucide-lock"
        :titulo="tk('SEM_ACESSO.TITULO')"
        :texto="tk('SEM_ACESSO.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            :para="listaDeCanais"
            :rotulo="tk('IR_PARA_CANAIS')"
          />
        </template>
      </AvisoDaJornada>

      <!-- Outro celular leu e ficou conectado de verdade: a pessoa escolhe, com os dois números na frente. -->
      <template v-else-if="tela === 'outro-numero'">
        <AvisoDaJornada
          alerta
          :titulo="tk('OUTRO_NUMERO.TITULO')"
          :texto="tk('OUTRO_NUMERO.TEXTO', { numero: inboxNumber })"
        >
          <p
            v-if="problem === 'failed'"
            role="alert"
            class="m-0 text-base font-semibold text-n-ruby-11"
          >
            {{ tk('OUTRO_NUMERO.NAO_DEU') }}
          </p>
        </AvisoDaJornada>
        <dl
          class="grid grid-cols-1 gap-3 p-0 m-0 sm:grid-cols-2"
          data-os-dois-numeros
        >
          <div class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1">
            <dt class="text-sm text-n-slate-11">
              {{ tk('OUTRO_NUMERO.CONECTADO') }}
            </dt>
            <dd class="m-0 text-lg font-semibold text-n-slate-12">
              {{ connectedNumber }}
            </dd>
          </div>
          <div class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1">
            <dt class="text-sm text-n-slate-11">
              {{ tk('OUTRO_NUMERO.DO_CANAL') }}
            </dt>
            <dd class="m-0 text-lg font-semibold text-n-slate-12">
              {{ inboxNumber }}
            </dd>
          </div>
        </dl>
        <div class="flex flex-col gap-3 sm:flex-row">
          <BotaoDaJornada
            data-conectar-certo
            icone="i-lucide-qr-code"
            :carregando="isReconnecting"
            :rotulo="tk('OUTRO_NUMERO.CERTO')"
            @click="tapReconnect"
          />
          <BotaoDaJornada
            data-de-proposito
            secundario
            :para="quemAtende"
            :rotulo="tk('OUTRO_NUMERO.DE_PROPOSITO')"
          />
        </div>
      </template>

      <!-- O celular leu: a tela segue sozinha para "Quem atende". O botão é a reserva, se a lista demorar a chegar. -->
      <AvisoDaJornada
        v-else-if="tela === 'conectou'"
        tom="verde"
        :titulo="tk('CONECTOU_AGORA')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-seguir
            seta
            :para="quemAtende"
            :rotulo="tk('CONTINUAR')"
          />
        </template>
      </AvisoDaJornada>

      <!-- O WhatsApp bloqueou o número. QR Code não resolve: o aviso de bloqueio de sempre, e a jornada pode seguir. -->
      <template v-else-if="tela === 'bloqueado'">
        <BloqueioDoWhatsapp
          no-canal
          :ate="ban.until"
          :causa="ban.cause"
          :numero="inboxNumber"
          :liberado="ban.released"
          :pode-trocar="canChangeNumber"
          :a-quem="askNames"
          :trocando="isReconnecting"
          @trocar="connectOtherNumber"
          @antigo="connectSameNumber"
        />
        <div class="flex flex-col sm:flex-row">
          <BotaoDaJornada
            data-seguir
            :secundario="!bloqueioComPrazo"
            seta
            :para="quemAtende"
            :rotulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.BLOQUEIO.SEGUIR')"
          />
        </div>
      </template>

      <!-- Esperas em que a pessoa não tem o que fazer aqui: a jornada segue enquanto isso. -->
      <AvisoDaJornada
        v-else-if="tela === 'nosso-lado' || tela === 'preparando'"
        tom="azul"
        :icone="tela === 'nosso-lado' ? 'i-lucide-wrench' : ''"
        :titulo="
          tela === 'nosso-lado'
            ? tk('NOSSO_LADO.TITULO')
            : tk('PREPARANDO.TITULO')
        "
        :texto="
          tela === 'nosso-lado'
            ? tk('NOSSO_LADO.TEXTO', { nome: canal.nome })
            : tk('PREPARANDO.TEXTO', { nome: canal.nome })
        "
      >
        <template #acoes>
          <BotaoDaJornada
            data-seguir
            seta
            :para="quemAtende"
            :rotulo="tk('ENQUANTO_ISSO')"
          />
          <PedirAjudaAEquipe discreto motivo="NAO_CONECTA" :caixa="inbox" />
        </template>
      </AvisoDaJornada>

      <!-- Outra pessoa da equipe já está conectando este canal: esta tela acompanha, e a jornada pode seguir. -->
      <AvisoDaJornada
        v-else-if="tela === 'outra-pessoa'"
        tom="azul"
        girando
        :titulo="
          otherPerson
            ? tk('OUTRA_PESSOA.COM_NOME', { nome: otherPerson })
            : tk('OUTRA_PESSOA.SEM_NOME')
        "
        :texto="tk('OUTRA_PESSOA.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-seguir
            secundario
            :para="quemAtende"
            :rotulo="tk('ENQUANTO_ISSO')"
          />
        </template>
      </AvisoDaJornada>

      <!-- O nosso sistema não respondeu, ou não deu nem repetindo sozinho: a tela continua tentando a cada minuto. -->
      <AvisoDaJornada
        v-else-if="tela === 'sistema-fora' || tela === 'nao-deu'"
        tom="azul"
        icone="i-lucide-wrench"
        :titulo="tk('NOSSO_LADO.TITULO')"
        :texto="
          tela === 'sistema-fora'
            ? tk('SISTEMA_FORA.TEXTO', { nome: canal.nome })
            : tk('NAO_DEU.TEXTO', { nome: canal.nome })
        "
      >
        <template #acoes>
          <BotaoDaJornada
            data-seguir
            seta
            :para="quemAtende"
            :rotulo="tk('ENQUANTO_ISSO')"
          />
          <BotaoDaJornada
            data-tentar-agora
            secundario
            icone="i-lucide-refresh-cw"
            :carregando="isReconnecting"
            :rotulo="tk('TENTAR_AGORA')"
            @click="tapReconnect"
          />
        </template>
        <template #rodape>
          <div
            class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
          >
            {{ tk('CONTINUA_CRIADO') }}
            <PedirAjudaAEquipe discreto motivo="NAO_CONECTA" :caixa="inbox" />
          </div>
        </template>
      </AvisoDaJornada>

      <!-- O QR Code foi lido por outro celular, que não ficou conectado. -->
      <AvisoDaJornada
        v-else-if="tela === 'celular-errado'"
        alerta
        :titulo="tk('ERRADO.TITULO')"
        :texto="tk('ERRADO.TEXTO', { numero: inboxNumber })"
      >
        <template #acoes>
          <BotaoDaJornada
            data-mostrar-outro
            icone="i-lucide-qr-code"
            :carregando="isReconnecting"
            :rotulo="tk('MOSTRAR_OUTRO')"
            @click="tapReconnect"
          />
        </template>
      </AvisoDaJornada>

      <!-- O QR Code venceu depois da última renovação, ou a conexão está parada: um botão só. -->
      <AvisoDaJornada
        v-else-if="tela === 'venceu' || tela === 'nao-conectado'"
        :alerta="tela === 'venceu'"
        :icone="tela === 'venceu' ? 'i-lucide-timer-off' : 'i-lucide-qr-code'"
        :titulo="
          tela === 'venceu' ? tk('VENCEU.TITULO') : tk('NAO_CONECTADO.TITULO')
        "
        :texto="
          tela === 'venceu' ? tk('VENCEU.TEXTO') : tk('NAO_CONECTADO.TEXTO')
        "
      >
        <template #acoes>
          <BotaoDaJornada
            data-mostrar-qr
            icone="i-lucide-qr-code"
            :carregando="isReconnecting"
            :rotulo="tela === 'venceu' ? tk('MOSTRAR_OUTRO') : tk('MOSTRAR')"
            @click="tapReconnect"
          />
        </template>
      </AvisoDaJornada>

      <!-- O número deste canal está preso em outro lugar: cada caso com o botão que resolve. -->
      <template v-else-if="tela === 'preso'">
        <AvisoDaJornada
          v-if="blockReason === 'same_account' && otherInbox"
          data-preso="same_account"
          alerta
          :titulo="tk('PRESO.OUTRO_CANAL_TITULO', { outro: otherInbox.name })"
          :texto="
            canOpenOther
              ? tk('PRESO.OUTRO_CANAL_TEXTO', { outro: otherInbox.name })
              : tk('PRESO.OUTRO_CANAL_PEDIR', { outro: otherInbox.name })
          "
        >
          <template #acoes>
            <BotaoDaJornada
              v-if="canOpenOther"
              data-abrir-outro
              seta
              :rotulo="tk('PRESO.ABRIR', { outro: otherInbox.name })"
              @click="openOther"
            />
            <BotaoDaJornada
              data-apagar-este
              :secundario="canOpenOther"
              icone="i-lucide-trash-2"
              :rotulo="tk('PRESO.APAGAR_ESTE', { nome: canal.nome })"
              @click="emit('apagar')"
            />
          </template>
        </AvisoDaJornada>
        <AvisoDaJornada
          v-else-if="blockReason === 'other_account'"
          data-preso="other_account"
          alerta
          :titulo="tk('PRESO.OUTRA_CONTA_TITULO')"
          :texto="tk('PRESO.OUTRA_CONTA_TEXTO')"
        >
          <ol class="flex flex-col gap-3 p-0 m-0 list-none" data-passos-preso>
            <li
              v-for="n in 3"
              :key="n"
              class="flex items-start gap-3 text-base leading-relaxed text-n-slate-12"
            >
              <span
                class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-7 bg-n-amber-4 text-n-amber-11"
                aria-hidden="true"
              >
                {{ n }}
              </span>
              {{ tk(`PRESO.OUTRA_CONTA_PASSO_${n}`) }}
            </li>
          </ol>
          <template #rodape>
            <p class="m-0 text-base text-n-slate-11">
              {{ tk('PRESO.OUTRA_CONTA_NAO_E_SUA') }}
            </p>
          </template>
          <template #acoes>
            <BotaoDaJornada
              data-ja-apaguei
              :carregando="isReconnecting"
              :rotulo="tk('PRESO.JA_APAGUEI')"
              @click="tryAgainBlocked"
            />
            <PedirAjudaAEquipe motivo="OUTRA_CONTA" :caixa="inbox" />
          </template>
        </AvisoDaJornada>
        <AvisoDaJornada
          v-else-if="blockReason === 'outside'"
          data-preso="outside"
          alerta
          :titulo="tk('PRESO.OUTRO_SISTEMA_TITULO')"
          :texto="tk('PRESO.OUTRO_SISTEMA_TEXTO')"
        >
          <p class="m-0 text-base text-n-slate-11">
            {{ tk('PRESO.CONFERE_SOZINHA') }}
          </p>
          <template #acoes>
            <PedirAjudaAEquipe
              motivo="OUTRO_SISTEMA"
              :caixa="inbox"
              principal
            />
          </template>
        </AvisoDaJornada>
        <AvisoDaJornada
          v-else
          data-preso="nao-confere"
          alerta
          :titulo="tk('PRESO.NAO_CONFERE_TITULO')"
          :texto="tk('PRESO.NAO_CONFERE_TEXTO')"
        >
          <template #acoes>
            <PedirAjudaAEquipe motivo="NAO_CONFERE" :caixa="inbox" principal />
          </template>
        </AvisoDaJornada>
      </template>

      <!-- Não deu para ver a conexão: a tela tenta sozinha, e o botão pede o QR Code. -->
      <AvisoDaJornada
        v-else-if="tela === 'sem-resposta'"
        tom="azul"
        icone="i-lucide-cloud-off"
        :titulo="tk('SEM_RESPOSTA.TITULO')"
        :texto="tk('SEM_RESPOSTA.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-mostrar-qr
            icone="i-lucide-qr-code"
            :carregando="isReconnecting"
            :rotulo="tk('MOSTRAR')"
            @click="tapReconnect"
          />
          <BotaoDaJornada
            data-seguir
            secundario
            :para="quemAtende"
            :rotulo="tk('ENQUANTO_ISSO')"
          />
          <PedirAjudaAEquipe discreto motivo="NAO_CONECTA" :caixa="inbox" />
        </template>
      </AvisoDaJornada>

      <!-- O código para digitar no WhatsApp do celular do número: o caminho de quem abriu o painel nesse mesmo celular. -->
      <template v-else-if="tela === 'codigo'">
        <p
          data-pairing-code
          role="status"
          :aria-label="`${tk('CODIGO.ROTULO')}: ${pairingCode}`"
          class="self-center px-5 py-4 m-0 font-mono text-4xl font-bold tracking-widest text-center rounded-2xl bg-n-alpha-1 text-n-slate-12 sm:text-5xl"
        >
          {{ pairingCode }}
        </p>
        <ol class="flex flex-col gap-4 p-0 m-0 list-none" data-passos>
          <li
            v-for="(passo, indice) in passosDoCodigo"
            :key="passo"
            class="flex items-start gap-3"
          >
            <span
              class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-7 bg-n-blue-3 text-n-blue-11"
              aria-hidden="true"
            >
              {{ indice + 1 }}
            </span>
            <span class="text-base leading-relaxed text-n-slate-12">
              {{ passo }}
            </span>
          </li>
        </ol>
        <p class="m-0 text-base text-n-slate-11">
          {{ tk('CODIGO.FICA_AQUI') }}
        </p>
        <div class="flex flex-col gap-3 sm:flex-row sm:flex-wrap">
          <BotaoDaJornada
            data-copiar-codigo
            :icone="copiou ? 'i-lucide-check' : 'i-lucide-copy'"
            :rotulo="copiou ? tk('CODIGO.COPIADO') : tk('CODIGO.COPIAR')"
            @click="copiarCodigo"
          />
          <BotaoDaJornada
            data-outro-codigo
            secundario
            icone="i-lucide-rotate-ccw"
            :carregando="askingCode"
            :rotulo="tk('CODIGO.OUTRO')"
            @click="requestCode"
          />
          <BotaoDaJornada
            data-voltar-ao-qr
            secundario
            icone="i-lucide-qr-code"
            :rotulo="tk('CODIGO.VOLTAR_AO_QR')"
            @click="showCode = false"
          />
        </div>
      </template>

      <!-- O QR Code não chegou. Com número no canal, o código resolve sem ele. -->
      <AvisoDaJornada
        v-else-if="tela === 'qr-demorando'"
        icone="i-lucide-hourglass"
        :titulo="tk('QR_DEMORANDO.TITULO')"
        :texto="
          codeFailed
            ? ''
            : tk(
                canUseCode
                  ? 'QR_DEMORANDO.COM_CODIGO'
                  : 'QR_DEMORANDO.SEM_CODIGO'
              )
        "
      >
        <div v-if="codeFailed" role="alert" class="flex flex-col gap-1">
          <p class="m-0 text-base font-semibold text-n-ruby-11">
            {{ tk('CODIGO.NAO_DEU_TITULO') }}
          </p>
          <p class="m-0 text-base leading-relaxed text-n-slate-12">
            <span class="md:hidden">
              {{ tk('CODIGO.NAO_DEU_CELULAR', { nome: canal.nome }) }}
            </span>
            <span class="hidden md:inline">
              {{ tk('CODIGO.NAO_DEU_COMPUTADOR') }}
            </span>
          </p>
        </div>
        <template #acoes>
          <BotaoDaJornada
            v-if="podeUsarCodigo"
            data-usar-codigo
            icone="i-lucide-keyboard"
            :carregando="askingCode"
            :rotulo="tk('USAR_CODIGO')"
            @click="requestCode"
          />
          <BotaoDaJornada
            data-mostrar-outro
            icone="i-lucide-refresh-cw"
            :secundario="podeUsarCodigo"
            :carregando="isReconnecting"
            :rotulo="tk('QR_DEMORANDO.TENTAR')"
            @click="tapReconnect"
          />
          <PedirAjudaAEquipe
            v-if="!canUseCode"
            discreto
            motivo="NAO_CONECTA"
            :caixa="inbox"
          />
        </template>
      </AvisoDaJornada>

      <!-- Conferindo, preparando o QR Code ou terminando de conectar. Demorou: o botão de recomeçar e a ajuda. -->
      <AvisoDaJornada
        v-else-if="tela === 'esperando'"
        data-esperando
        :tom="stalled ? 'ambar' : 'azul'"
        :girando="!stalled"
        :icone="stalled ? 'i-lucide-hourglass' : ''"
        :titulo="espera.titulo"
        :texto="espera.texto"
      >
        <template v-if="stalled" #acoes>
          <BotaoDaJornada
            data-recomecar
            icone="i-lucide-refresh-cw"
            :carregando="isReconnecting"
            :rotulo="tk('RECOMECAR')"
            @click="tapReconnect"
          />
        </template>
        <template v-if="stalled" #rodape>
          <div
            class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
          >
            {{ tk('CONTINUA_CRIADO') }}
            <PedirAjudaAEquipe discreto motivo="NAO_CONECTA" :caixa="inbox" />
          </div>
        </template>
      </AvisoDaJornada>

      <!-- O QR Code, com os passos ao lado. No celular, o código para digitar vem primeiro: ele não lê a própria tela. -->
      <div
        v-else
        class="grid grid-cols-1 gap-6 md:grid-cols-[auto_1fr] md:gap-x-10 md:items-start"
      >
        <div
          class="flex flex-col items-center gap-3 md:row-span-2"
          data-qr-code
        >
          <div
            class="grid p-3 bg-white shadow-sm place-items-center rounded-2xl size-64 ring-1 ring-n-weak"
          >
            <img :src="qrDataUrl" :alt="tk('IMAGEM')" class="size-full" />
          </div>
          <p
            v-if="timeLeft"
            class="m-0 text-base font-semibold tabular-nums text-n-slate-12"
          >
            {{ tk('TEMPO', { tempo: timeLeft }) }}
          </p>
          <button
            type="button"
            data-mostrar-outro
            :disabled="isReconnecting"
            class="inline-flex items-center gap-1.5 px-2 text-sm font-semibold rounded-lg min-h-11 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 disabled:opacity-70"
            @click="tapReconnect"
          >
            <span
              class="size-4 i-lucide-refresh-cw"
              :class="{
                'animate-spin motion-reduce:animate-none': isReconnecting,
              }"
              aria-hidden="true"
            />
            {{ tk('MOSTRAR_OUTRO') }}
          </button>
        </div>

        <div class="flex flex-col gap-4">
          <ol class="flex flex-col gap-4 p-0 m-0 list-none" data-passos>
            <li
              v-for="(passo, indice) in passosDoQr"
              :key="passo"
              class="flex items-start gap-3"
            >
              <span
                class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-7 bg-n-blue-3 text-n-blue-11"
                aria-hidden="true"
              >
                {{ indice + 1 }}
              </span>
              <span class="text-base leading-relaxed text-n-slate-12">
                {{ passo }}
              </span>
            </li>
          </ol>
          <p class="flex items-start gap-2 m-0 text-sm text-n-slate-11">
            <span
              class="i-lucide-info size-4 shrink-0 mt-0.5"
              aria-hidden="true"
            />
            {{ tk('DICA') }}
          </p>
          <BotaoDaJornada
            v-if="otherNumber || sameNumber"
            data-desistir
            secundario
            class="self-start"
            icone="i-lucide-chevron-left"
            :rotulo="otherNumber ? tk('DESISTIR_OUTRO') : tk('VOLTAR')"
            @click="cancelChoice"
          />
        </div>

        <!-- Quem está no próprio celular do número. No celular, sobe para antes do QR Code, com o botão em destaque. -->
        <div
          v-if="!otherNumber"
          data-mesmo-celular
          class="flex flex-col items-start order-first gap-3 p-4 rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 md:order-none md:col-start-2 md:bg-n-alpha-1 md:ring-n-weak"
          :class="{ 'md:hidden': !podeUsarCodigo && !codeFailed }"
        >
          <p class="m-0 text-base leading-relaxed text-n-slate-12">
            <strong class="font-semibold">
              {{ tk('MESMO_CELULAR.PERGUNTA') }}
            </strong>
            {{ tk('MESMO_CELULAR.TEXTO') }}
            <template v-if="!podeUsarCodigo && !codeFailed">
              {{ tk('MESMO_CELULAR.SEM_CODIGO', { nome: canal.nome }) }}
            </template>
          </p>
          <div v-if="codeFailed" role="alert" class="flex flex-col gap-1">
            <p class="m-0 text-base font-semibold text-n-ruby-11">
              {{ tk('CODIGO.NAO_DEU_TITULO') }}
            </p>
            <p class="m-0 text-base leading-relaxed text-n-slate-12">
              <span class="md:hidden">
                {{ tk('CODIGO.NAO_DEU_CELULAR', { nome: canal.nome }) }}
              </span>
              <span class="hidden md:inline">
                {{ tk('CODIGO.NAO_DEU_COMPUTADOR') }}
              </span>
            </p>
          </div>
          <BotaoDaJornada
            v-if="codeFailed && canUseCode"
            data-tentar-codigo
            secundario
            class="w-full md:w-auto"
            icone="i-lucide-rotate-ccw"
            :carregando="askingCode"
            :rotulo="tk('CODIGO.TENTAR_DE_NOVO')"
            @click="requestCode"
          />
          <template v-if="podeUsarCodigo">
            <BotaoDaJornada
              data-usar-codigo
              class="w-full md:hidden"
              icone="i-lucide-keyboard"
              :carregando="askingCode"
              :rotulo="tk('MESMO_CELULAR.BOTAO')"
              @click="requestCode"
            />
            <BotaoDaJornada
              data-usar-codigo
              secundario
              class="hidden md:inline-flex"
              icone="i-lucide-keyboard"
              :carregando="askingCode"
              :rotulo="tk('MESMO_CELULAR.BOTAO')"
              @click="requestCode"
            />
          </template>
        </div>
      </div>

      <!-- As saídas de quem não vai ler agora: seguir a jornada, ou apagar o canal vazio se o número estava errado. -->
      <div
        v-if="mostraRodape"
        data-outras-saidas
        class="flex flex-col gap-1 pt-5 border-t border-n-weak"
      >
        <p
          class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
        >
          <span class="font-semibold text-n-slate-12">
            {{
              tela === 'preso'
                ? tk('SEM_CELULAR.PERGUNTA_PRESO')
                : tk('SEM_CELULAR.PERGUNTA')
            }}
          </span>
          <router-link
            :to="quemAtende"
            data-ler-depois
            class="inline-flex items-center font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          >
            {{
              tela === 'preso' ? tk('ENQUANTO_ISSO') : tk('SEM_CELULAR.ACAO')
            }}
          </router-link>
        </p>
        <p
          class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
        >
          <span class="font-semibold text-n-slate-12">
            {{ tk('NUMERO_ERRADO.PERGUNTA') }}
          </span>
          <button
            type="button"
            data-numero-errado
            class="inline-flex items-center p-0 font-semibold underline rounded-lg text-start min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="emit('apagar')"
          >
            {{ tk('NUMERO_ERRADO.ACAO') }}
          </button>
        </p>
      </div>
    </section>
  </MolduraDaJornada>
</template>
