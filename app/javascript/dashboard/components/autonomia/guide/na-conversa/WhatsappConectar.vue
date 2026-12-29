<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useEventListener, useMediaQuery } from '@vueuse/core';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { useFusoDaConta } from 'dashboard/components-next/CampaignResult/quandoNaConta';
import { quandoVolta } from 'dashboard/components-next/conversa-canal/faixa-whatsapp/quandoVolta';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { abrirWhatsapp } from 'dashboard/components-next/onboarding/com-guia/conectar/abrirWhatsapp';
import LinkDaCena from 'dashboard/components-next/onboarding/com-guia/conectar/LinkDaCena.vue';
import PedirAoSuporte from 'dashboard/components-next/onboarding/com-guia/conectar/PedirAoSuporte.vue';
import { useAparelho } from 'dashboard/components-next/onboarding/com-guia/conectar/useAparelho';
import PassosDoCartao from './PassosDoCartao.vue';

// #4253 — ler o QR Code do WhatsApp sem sair da conversa. No celular, que não lê
// a própria tela, o código para colar. O que vence é trocado sozinho (useAparelho),
// e o cartão diz quando conectou.
const props = defineProps({
  // Com o nome `inbox`, como a conexão espera.
  inbox: { type: Object, required: true },
  // A conexão pelo caminho da pessoa (conexaoCuidadosa).
  api: { type: Object, required: true },
});
const emit = defineEmits(['conectou', 'mudou']);

const { t, locale } = useI18n();
const texto = (chave, dados) =>
  t(`AUTONOMIA_GUIDE.NA_CONVERSA.WHATSAPP.${chave}`, dados || {});
// As frases dos Primeiros passos que servem aqui sem mudar.
const daJornada = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.CONECTAR.${chave}`, dados || {});

const noCelular = useMediaQuery('(max-width: 767px)');
const temNumero = Boolean(props.inbox.waha_phone_number);
// qr | codigo | aviso
const modo = ref(noCelular.value && temNumero ? 'codigo' : 'qr');

const { conexao, tela, comum, semCodigo, insistiu, tentarCodigo, terminando } =
  useAparelho(
    props,
    computed(() => modo.value !== 'qr')
  );
const { pairingCode: codigo, qrDataUrl, canUseCode, otherNumber } = conexao;

watch(
  tela,
  agora => {
    if (agora === 'conectou') emit('conectou');
    if (
      agora === 'qr-demorando' &&
      canUseCode.value &&
      !semCodigo.value &&
      modo.value === 'qr'
    )
      modo.value = 'codigo';
  },
  { immediate: true }
);
// O código só serve para o número da caixa: ligando com outro, o QR Code.
watch(
  canUseCode,
  pode => {
    if (!pode) modo.value = 'qr';
  },
  { immediate: true }
);
// O código não veio no computador: volta para o QR Code, que está pronto.
watch(semCodigo, falhou => {
  if (falhou && !noCelular.value) modo.value = 'qr';
});

const numero = computed(() =>
  telefoneNoTexto(props.inbox.waha_phone_number || props.inbox.name)
    .replaceAll(' ', '\u00a0')
    .replaceAll('-', '\u2011')
);

// Foi ao WhatsApp colar: se não chegou o aviso, há outro caminho.
const copiou = ref(false);
const naoCopiou = ref(false);
const voltou = ref(false);
const copiarEAbrir = async () => {
  try {
    if (!naoCopiou.value) await copyTextToClipboard(codigo.value);
  } catch {
    // Sem o código na mão, abrir o WhatsApp a deixaria sem o que colar.
    naoCopiou.value = true;
    return;
  }
  copiou.value = true;
  abrirWhatsapp();
};
useEventListener(document, 'visibilitychange', () => {
  if (!document.hidden && copiou.value) voltou.value = true;
});
watch(codigo, () => {
  copiou.value = false;
  voltou.value = false;
});
const botaoDoCodigo = computed(() => {
  if (naoCopiou.value) return daJornada('CODIGO.ABRIR');
  return daJornada(copiou.value ? 'CODIGO.COPIAR_DE_NOVO' : 'CODIGO.COPIAR');
});

const DO_NOSSO_LADO = {
  'nosso-lado': 'PROBLEMA_NOSSO',
  preparando: 'PREPARANDO_NUMERO',
  'sistema-fora': 'CONEXAO_SEM_RESPOSTA',
  'sem-resposta': 'CONEXAO_SEM_RESPOSTA',
  'nao-deu': 'NAO_CONECTA',
};
const fuso = useFusoDaConta();
const bloqueadoAte = computed(() => {
  const fim = conexao.ban.value?.until;
  if (!fim || fim * 1000 <= Date.now()) return '';
  const quando = quandoVolta(fim, {
    fuso: fuso.value,
    locale: locale?.value,
    t,
  });
  return daJornada('BLOQUEADO.ATE', { quando });
});

// O que o cartão mostra agora.
const cena = computed(() => {
  if (tela.value === 'sem-acesso') return 'sem-acesso';
  if (terminando.value) return 'conectando';
  if (['bloqueado', 'preso', 'outra-pessoa'].includes(tela.value))
    return tela.value;
  if (DO_NOSSO_LADO[tela.value]) return 'nosso';
  if (['outro-numero', 'celular-errado'].includes(tela.value)) return 'outro';
  if (!comum.value) return 'parou';
  if (modo.value !== 'qr' && semCodigo.value) return 'sem-codigo';
  return modo.value;
});
const parou = computed(() =>
  tela.value === 'venceu' ? 'VENCEU' : 'DEMORANDO'
);

const outroCodigo = () => {
  props.api.comecarDoZero();
  conexao.tapReconnect();
};

// O raro (número bloqueado, preso em outro lugar) se resolve na tela da conexão.
const route = useRoute();
const router = useRouter();
const abrirConexao = () => {
  const { accountId } = route.params;
  router.push(
    props.inbox.via === 'gestor'
      ? {
          name: 'settings_inbox_show',
          params: { accountId, inboxId: props.inbox.id, tab: 'connection' },
        }
      : {
          name: 'autonomia_invite_connection',
          params: { accountId, inboxId: props.inbox.id },
        }
  );
};

// O cartão mudou de tamanho: quem rola a conversa o mantém inteiro à vista.
onMounted(() => emit('mudou'));
watch(cena, () => emit('mudou'), { flush: 'post' });

const CHAVES = 'AUTONOMIA_GUIDE.NA_CONVERSA.WHATSAPP';
const passos = (nome, quantos) =>
  Array.from({ length: quantos }, (_, i) => `${CHAVES}.${nome}_${i + 1}`);
const cola = computed(() => noCelular.value && !naoCopiou.value);
const passosDoAviso = computed(() => [
  ...passos('PASSO_AVISO', 2),
  `${CHAVES}.PASSO_AVISO_3${cola.value ? '_COLE' : ''}`,
]);
const CODIGO =
  'mb-0 mt-3 grid min-h-[4.75rem] place-items-center rounded-xl bg-n-slate-3 px-3 text-center font-mono text-[2rem] font-bold leading-none tracking-[0.06em] text-n-slate-12';
</script>

<template>
  <div data-cena-do-whatsapp :data-cena="cena">
    <template v-if="cena === 'conectando'">
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{ daJornada('TERMINANDO.TITULO') }}
      </h3>
      <p
        class="mb-0 mt-2 flex items-center gap-2 text-base text-n-slate-11"
        role="status"
      >
        <Spinner :size="20" class="shrink-0 text-n-brand" />
        {{ daJornada('TERMINANDO.ESPERA') }}
      </p>
    </template>

    <template v-else-if="cena === 'outra-pessoa'">
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{
          conexao.otherPerson.value
            ? daJornada('OUTRA_PESSOA.COM_NOME', {
                nome: conexao.otherPerson.value,
              })
            : daJornada('OUTRA_PESSOA.SEM_NOME')
        }}
      </h3>
      <p
        class="mb-0 mt-2 flex items-center gap-2 text-base text-n-slate-11"
        role="status"
      >
        <Spinner :size="20" class="shrink-0 text-n-brand" />
        {{ daJornada('OUTRA_PESSOA.ESPERA') }}
      </p>
    </template>

    <template v-else-if="cena === 'nosso'">
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{ daJornada('NOSSO_LADO.TITULO') }}
      </h3>
      <p class="mb-0 mt-2 text-base text-n-slate-11">
        {{ texto('NOSSO_TEXTO') }}
      </p>
      <PedirAoSuporte
        principal
        class="mt-4 [&_button]:w-full [&_button]:!rounded-lg [&_button]:!font-normal"
        :motivo="DO_NOSSO_LADO[tela]"
        :caixa="inbox"
        :rotulo="daJornada('NOSSO_LADO.SUPORTE')"
      />
    </template>

    <template v-else-if="cena === 'outro'">
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{ daJornada('ENTROU_OUTRO.TITULO') }}
      </h3>
      <p class="mb-0 mt-2 text-base text-n-slate-11">
        {{ texto('OUTRO_TEXTO', { numero }) }}
      </p>
      <Button
        lg
        class="mt-4 w-full"
        :label="daJornada('ENTROU_OUTRO.BOTAO')"
        :is-loading="conexao.isReconnecting.value"
        @click="outroCodigo"
      />
    </template>

    <template v-else-if="cena === 'bloqueado' || cena === 'preso'">
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{
          cena === 'preso'
            ? texto('PRESO_TITULO')
            : daJornada('BLOQUEADO.TITULO')
        }}
      </h3>
      <p
        v-if="cena === 'bloqueado'"
        class="mb-0 mt-2 text-base text-n-slate-11"
      >
        {{ bloqueadoAte || texto('BLOQUEADO_SEM_PRAZO') }}
      </p>
      <Button
        lg
        class="mt-4 w-full"
        :label="texto('VER_O_QUE_FAZER')"
        @click="abrirConexao"
      />
    </template>

    <p
      v-else-if="cena === 'sem-acesso'"
      class="mb-0 text-base text-n-slate-11"
      role="status"
    >
      {{ texto('SEM_ACESSO') }}
    </p>

    <template v-else-if="cena === 'parou'">
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{ daJornada(`${parou}.TITULO`) }}
      </h3>
      <p class="mb-0 mt-2 text-base text-n-slate-11">
        {{ daJornada(`${parou}.TEXTO`) }}
      </p>
      <Button
        lg
        class="mt-4 w-full"
        :label="daJornada(`${parou}.BOTAO`)"
        :is-loading="conexao.isReconnecting.value"
        @click="conexao.tapReconnect()"
      />
      <PedirAoSuporte
        v-if="parou === 'DEMORANDO'"
        class="-mb-2"
        motivo="NAO_CONECTA"
        :caixa="inbox"
        :rotulo="daJornada('NOSSO_LADO.SUPORTE')"
      />
    </template>

    <template v-else-if="cena === 'sem-codigo'">
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{ texto('SEM_CODIGO') }}
      </h3>
      <Button
        lg
        class="mt-4 w-full"
        :label="daJornada('SEM_CODIGO.BOTAO')"
        @click="tentarCodigo"
      />
      <PedirAoSuporte
        v-if="insistiu"
        class="-mb-2"
        motivo="NAO_CONECTA"
        :caixa="inbox"
        :rotulo="daJornada('NOSSO_LADO.SUPORTE')"
      />
      <LinkDaCena
        v-else
        class="-mb-2"
        :rotulo="texto('EM_OUTRO_CELULAR')"
        @click="modo = 'qr'"
      />
    </template>

    <template v-else-if="cena === 'aviso'">
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        {{ daJornada('AVISO.TITULO') }}
      </h3>
      <p v-if="!cola" :class="CODIGO" data-codigo>{{ codigo || '\u00a0' }}</p>
      <PassosDoCartao class="mt-3" :passos="passosDoAviso" />
      <Button
        v-if="noCelular"
        lg
        class="mt-4 w-full"
        :icon="naoCopiou ? '' : 'i-lucide-copy'"
        :disabled="!codigo"
        :label="botaoDoCodigo"
        @click="copiarEAbrir"
      />
      <LinkDaCena
        class="-mb-2"
        :rotulo="noCelular ? daJornada('VOLTAR_AO_CODIGO') : texto('VER_QR')"
        @click="modo = noCelular ? 'codigo' : 'qr'"
      />
    </template>

    <template v-else>
      <h3 class="mb-0 text-base font-semibold text-n-slate-12">
        <template v-if="cena === 'qr'">{{ texto('QR_TITULO') }}</template>
        <template v-else-if="cola">
          {{ daJornada('CODIGO.TITULO_CELULAR') }}
        </template>
        <template v-else>{{ texto('DIGITE_TITULO') }}</template>
      </h3>
      <p class="mb-0 mt-2 text-base text-n-slate-11">
        {{ otherNumber ? texto('PARA_O_NOVO') : daJornada('PARA', { numero }) }}
      </p>

      <template v-if="cena === 'qr'">
        <div
          class="mx-auto my-3 grid size-[12.75rem] place-items-center rounded-xl border border-n-weak bg-white p-2 md:size-[14.75rem] md:[@media(max-height:700px)]:size-[12.75rem]"
          data-qr
        >
          <img
            v-if="qrDataUrl"
            :src="qrDataUrl"
            :alt="daJornada('QR.IMAGEM')"
            class="size-full"
          />
          <Spinner v-else :size="24" class="text-[#60646c]" />
        </div>
        <PassosDoCartao :passos="passos('PASSO_QR', 3)" />
        <LinkDaCena
          v-if="canUseCode && !semCodigo"
          class="-mb-2"
          :rotulo="
            daJornada(noCelular ? 'VOLTAR_AO_CODIGO' : 'QR.NAO_CONSEGUI')
          "
          @click="modo = 'codigo'"
        />
        <!-- O código também não veio: o suporte. -->
        <PedirAoSuporte
          v-else
          class="-mb-2"
          motivo="NAO_CONECTA"
          :caixa="inbox"
          :rotulo="daJornada('NOSSO_LADO.SUPORTE')"
        />
      </template>

      <template v-else>
        <p
          :class="[CODIGO, { 'motion-safe:animate-pulse': !codigo }]"
          role="status"
          data-codigo
        >
          <span v-if="codigo">{{ codigo }}</span>
          <span
            v-else
            class="font-sans text-base font-normal tracking-normal text-n-slate-11"
          >
            {{ daJornada('CODIGO.PREPARANDO') }}
          </span>
        </p>
        <template v-if="noCelular">
          <Button
            lg
            class="mt-4 w-full"
            :icon="naoCopiou ? '' : 'i-lucide-copy'"
            :disabled="!codigo"
            :label="botaoDoCodigo"
            @click="copiarEAbrir"
          />
          <p class="mb-0 mt-3 text-base text-n-slate-11">
            {{ texto(cola ? 'DICA_COLE' : 'DICA_DIGITE') }}
          </p>
          <LinkDaCena
            v-if="copiou || naoCopiou"
            class="-mb-2 mt-1"
            :rotulo="daJornada('CODIGO.NAO_CHEGOU')"
            @click="modo = 'aviso'"
          />
          <LinkDaCena
            v-else
            class="-mb-2 mt-1"
            :rotulo="texto('EM_OUTRO_CELULAR')"
            @click="modo = 'qr'"
          />
        </template>
        <template v-else>
          <PassosDoCartao class="mt-3" :passos="passos('PASSO_CODIGO', 2)" />
          <div class="-mb-2 flex flex-wrap gap-x-6">
            <LinkDaCena
              :rotulo="daJornada('CODIGO.NAO_CHEGOU')"
              @click="modo = 'aviso'"
            />
            <LinkDaCena :rotulo="texto('VER_QR')" @click="modo = 'qr'" />
          </div>
        </template>
      </template>
    </template>
  </div>
</template>
