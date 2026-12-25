<script setup>
// #3651 PR 2 — o Pronto do WhatsApp da Twilio. Daqui não dá para configurar o painel de lá: falta a pessoa colar o
// endereço que recebe as mensagens, e o título diz isso (a última etapa não ganha o ✓). Também não dá para conferir se
// ela colou, então o botão não promete conferir: manda testar. O teste pede a prova real, uma mensagem chegando.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import NumeroComBandeira from '../NumeroComBandeira.vue';
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import PedirAjudaAEquipe from './PedirAjudaAEquipe.vue';
import { useFimDaJornada } from './fimDaJornada';
import { ROTAS, rotaDoPasso } from './jornada';

const props = defineProps({
  caixa: { type: Object, required: true },
  numero: { type: String, default: '' },
  quemAtende: { type: String, default: '' },
  semEquipe: { type: Boolean, default: false },
});

const { t } = useI18n();
const route = useRoute();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.OFICIAL.TWILIO.${chave}`, valores);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tp = chave => t(`CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.${chave}`);

const testando = ref(false);
// O teste não deu, aqui ou nos Primeiros passos: a tela volta ao passo com o que conferir, e o suporte vira a saída
// principal.
const naoChegou = ref(route.query.nao_chegou === '1');
const endereco = computed(() => props.caixa.callback_webhook_url || '');
const copiou = ref(false);
// O navegador pode recusar a cópia: o endereço continua na tela, inteiro, para copiar à mão.
const copiar = async () => {
  try {
    await copyTextToClipboard(endereco.value);
    copiou.value = true;
  } catch {
    copiou.value = false;
  }
};

const numeroInteiro = computed(() =>
  String(telefoneNoTexto(props.numero || '') || '')
    .replaceAll(' ', ' ')
    .replaceAll('-', '‑')
);
// Quem veio do Guia testa com ele: a tela do teste daqui pediria o mesmo "oi" duas vezes (#4087).
const {
  comOGuia,
  destino: verConversas,
  rotulo: rotuloFinal,
} = useFimDaJornada({
  canal: () => props.caixa,
  conversas: () => ({
    name: 'inbox_dashboard',
    params: { accountId: route.params.accountId, inbox_id: props.caixa.id },
  }),
  rotulo: () => tk('TESTE.ABRIR'),
});
const suportePrimeiro = computed(() => naoChegou.value && !comOGuia.value);
const rotuloDoTeste = computed(() => {
  if (naoChegou.value) return tk('TESTE_DE_NOVO');
  return comOGuia.value
    ? t('ONBOARDING_TRAIL.COM_GUIA.CONECTAR.JA_COLEI')
    : tk('JA_COLEI');
});
const pendentes = computed(() => [...(props.semEquipe ? [2] : []), 3]);
const passosDoTeste = computed(() => [
  tk('TESTE.PASSO_1', { numero: numeroInteiro.value }),
  tk('TESTE.PASSO_2'),
]);
</script>

<template>
  <MolduraDaJornada
    :passo="3"
    oficial
    :titulo="testando ? tk('TESTE.TITULO') : tk('TITULO')"
    :pendentes="testando ? [] : pendentes"
  >
    <!-- Quem veio do Guia: o título já diz o que falta, e o botão cabe na primeira tela do celular. -->
    <template v-if="!comOGuia" #apoio>
      <p>{{ testando ? tk('TESTE.APOIO') : tk('APOIO') }}</p>
    </template>

    <section
      v-if="!testando"
      data-falta-um-passo
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <!-- O teste que não deu vira o mesmo aviso, em alerta: um só, com o endereço a conferir logo abaixo. -->
      <AvisoDaJornada
        v-if="endereco"
        :data-nao-chegou-aviso="naoChegou || null"
        :alerta="naoChegou"
        :icone="naoChegou ? '' : 'i-lucide-clipboard-paste'"
        :titulo="naoChegou ? tk('NAO_CHEGOU.TITULO') : tk('COLE.TITULO')"
        :texto="naoChegou ? tk('NAO_CHEGOU.TEXTO') : tk('COLE.TEXTO')"
      >
        <div
          data-endereco-da-twilio
          class="flex flex-col gap-2 p-3 rounded-xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:flex-row sm:items-center"
        >
          <code
            class="flex-1 min-w-0 text-sm break-all select-all text-n-slate-12"
          >
            {{ endereco }}
          </code>
          <BotaoDaJornada
            data-copiar-endereco
            secundario
            :icone="copiou ? 'i-lucide-check' : 'i-lucide-copy'"
            :rotulo="copiou ? tk('COLE.COPIADO') : tk('COLE.COPIAR')"
            @click="copiar"
          />
        </div>
        <p
          v-if="copiou"
          role="status"
          class="m-0 text-sm font-semibold text-n-teal-11"
        >
          {{ tk('COLE.COPIADO_TEXTO') }}
        </p>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else
        data-sem-endereco
        alerta
        :titulo="tk('SEM_ENDERECO.TITULO')"
        :texto="tk('SEM_ENDERECO.TEXTO')"
      />

      <dl
        data-resumo
        class="grid grid-cols-1 gap-3 p-0 m-0"
        :class="[
          quemAtende ? 'sm:grid-cols-3' : 'sm:grid-cols-2',
          { 'order-1': comOGuia },
        ]"
      >
        <div class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1">
          <dt class="text-sm text-n-slate-11">{{ tp('RESUMO.CANAL') }}</dt>
          <dd class="m-0 text-lg font-semibold break-words text-n-slate-12">
            {{ caixa.name }}
          </dd>
        </div>
        <div class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1">
          <dt class="text-sm text-n-slate-11">{{ tp('RESUMO.NUMERO') }}</dt>
          <dd class="m-0 text-lg font-semibold text-n-slate-12">
            <NumeroComBandeira :texto="numero" />
          </dd>
        </div>
        <div
          v-if="quemAtende"
          class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1"
        >
          <dt class="text-sm text-n-slate-11">{{ tp('RESUMO.QUEM') }}</dt>
          <dd class="m-0 text-lg font-semibold break-words text-n-slate-12">
            {{ quemAtende }}
          </dd>
        </div>
      </dl>

      <div class="flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-start">
        <!-- Depois do teste que não chegou, o suporte vem primeiro, como o botão principal de toda a jornada. Quem está
        com o Guia confere e testa de novo com ele. -->
        <PedirAjudaAEquipe
          v-if="suportePrimeiro"
          motivo="TWILIO_ENDERECO"
          :caixa="caixa"
          principal
        />
        <BotaoDaJornada
          v-if="endereco"
          data-fazer-teste
          seta
          :para="comOGuia ? verConversas : null"
          :rotulo="rotuloDoTeste"
          :secundario="suportePrimeiro"
          @click="testando = !comOGuia"
        />
        <BotaoDaJornada
          v-if="semEquipe"
          data-escolher-quem-atende
          secundario
          icone="i-lucide-users"
          :para="rotaDoPasso(route, ROTAS.QUEM)"
          :rotulo="tp('SEM_EQUIPE.ESCOLHER')"
        />
        <PedirAjudaAEquipe
          v-if="!suportePrimeiro"
          motivo="TWILIO_ENDERECO"
          :caixa="caixa"
          :principal="!endereco"
        />
      </div>
    </section>

    <section
      v-else
      data-teste
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <ol class="flex flex-col gap-4 p-0 m-0 list-none">
        <li
          v-for="(passo, indice) in passosDoTeste"
          :key="passo"
          class="flex items-start gap-3"
        >
          <span
            class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-8 bg-n-alpha-2 text-n-slate-12"
            aria-hidden="true"
          >
            {{ indice + 1 }}
          </span>
          <p class="m-0 text-base leading-relaxed text-n-slate-12">
            {{ passo }}
          </p>
        </li>
      </ol>
      <div class="flex flex-col gap-3 sm:flex-row">
        <BotaoDaJornada
          data-abrir-conversas
          seta
          :para="verConversas"
          :rotulo="rotuloFinal"
        />
        <BotaoDaJornada
          data-nao-chegou
          secundario
          :rotulo="tk('TESTE.NAO_CHEGOU')"
          @click="
            testando = false;
            naoChegou = true;
          "
        />
      </div>
    </section>
  </MolduraDaJornada>
</template>
