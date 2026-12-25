<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useEventListener } from '@vueuse/core';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';
import { useFusoDaConta } from 'dashboard/components-next/CampaignResult/quandoNaConta';
import { quandoVolta } from 'dashboard/components-next/conversa-canal/faixa-whatsapp/quandoVolta';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import TituloDaCena from '../TituloDaCena.vue';
import AcaoDaCena from './AcaoDaCena.vue';
import CenaEmUso from './CenaEmUso.vue';
import EsperaDaCena from './EsperaDaCena.vue';
import LinkDaCena from './LinkDaCena.vue';
import OpcaoDaCena from './OpcaoDaCena.vue';
import PassosDaCena from './PassosDaCena.vue';
import PedirAoSuporte from './PedirAoSuporte.vue';
import { abrirWhatsapp } from './abrirWhatsapp';
import { useAparelho } from './useAparelho';

// O WhatsApp do celular: no computador, o QR Code; no próprio celular da
// empresa, que não lê a própria tela, o código para colar.
const props = defineProps({
  // O canal. Com o nome `inbox`, como a conexão espera.
  inbox: { type: Object, required: true },
  noCelular: { type: Boolean, default: false },
  nome: { type: String, default: '' },
  voltou: { type: Boolean, default: false },
});
// `trocar`: corrige o número. `outro`: começa com um número diferente.
// `sumiu`: o canal não responde mais a ela.
const emit = defineEmits([
  'conectou',
  'trocar',
  'outro',
  'sumiu',
  'oficial',
  'fala',
]);
// qr | codigo | aviso
const modo = defineModel('modo', { type: String, default: 'qr' });

const { t, locale } = useI18n();
const RAIZ = 'ONBOARDING_TRAIL.COM_GUIA.CONECTAR';
const texto = (chave, dados) => t(`${RAIZ}.${chave}`, dados || {});

const {
  conexao,
  tela,
  comum,
  trocou,
  semCodigo,
  insistiu,
  tentarCodigo,
  terminando,
} = useAparelho(
  props,
  computed(() => props.noCelular || modo.value !== 'qr')
);
const { pairingCode: codigo, qrDataUrl } = conexao;
// O WhatsApp bloqueou o número: dá para começar já com outro.
const bloqueado = computed(() => tela.value === 'bloqueado');
// Outro celular leu o código, e o número que entrou não é o do canal.
const entrouOutro = computed(() =>
  ['outro-numero', 'celular-errado'].includes(tela.value)
);
// O número que não se solta: por que, nas palavras da cena "já está em uso".
const PRESO = {
  other_account: 'OUTRA_CONTA',
  outside: 'OUTRO_SISTEMA',
  same_account: 'MESMA_CONTA',
};
const parou = computed(() =>
  tela.value === 'venceu' ? 'VENCEU' : 'DEMORANDO'
);
const fuso = useFusoDaConta();
const ate = computed(() => {
  const fim = conexao.ban.value?.until;
  if (!fim || fim * 1000 <= Date.now()) return '';
  return quandoVolta(fim, { fuso: fuso.value, locale: locale?.value, t });
});

// O problema é nosso: o motivo que vai escrito no pedido ao suporte.
const DO_NOSSO_LADO = {
  'nosso-lado': 'PROBLEMA_NOSSO',
  preparando: 'PREPARANDO_NUMERO',
  'sistema-fora': 'CONEXAO_SEM_RESPOSTA',
  'sem-resposta': 'CONEXAO_SEM_RESPOSTA',
  'nao-deu': 'NAO_CONECTA',
};
const motivoNosso = computed(() => DO_NOSSO_LADO[tela.value]);
const daParaTentar = computed(() =>
  ['sistema-fora', 'sem-resposta', 'nao-deu'].includes(tela.value)
);

const numero = computed(() =>
  telefoneNoTexto(props.inbox.waha_phone_number || props.inbox.name || '')
    .replaceAll(' ', '\u00a0')
    .replaceAll('-', '\u2011')
);

const passosDoQr = [1, 2, 3].map(n => `${RAIZ}.QR.PASSO_${n}`);
const passosDoCodigo = [1, 2].map(n => `${RAIZ}.CODIGO.PASSO_${n}`);
// O navegador não deixou copiar: ela digita o que está na tela.
const naoCopiou = ref(false);
const cola = computed(() => props.noCelular && !naoCopiou.value);
const passosDoAviso = computed(() => [
  `${RAIZ}.AVISO.PASSO_1`,
  `${RAIZ}.AVISO.PASSO_2`,
  `${RAIZ}.AVISO.PASSO_3${cola.value ? '_CELULAR' : ''}`,
]);

// O QR Code não chegou: o código resolve sem ele.
watch(tela, agora => {
  if (agora === 'conectou') emit('conectou');
  if (agora === 'sem-acesso') emit('sumiu');
  if (agora === 'qr-demorando' && !semCodigo.value && modo.value === 'qr')
    modo.value = 'codigo';
});
if (tela.value === 'conectou') emit('conectou');
// O código não veio no computador: volta para o QR Code, que está pronto.
watch(semCodigo, falhou => {
  if (falhou && !props.noCelular) modo.value = 'qr';
});

// Foi ao WhatsApp colar e voltou: se não chegou o aviso, há outro caminho.
const copiou = ref(false);
const voltouDoWhatsapp = ref(false);
const copiarEAbrir = async () => {
  if (naoCopiou.value) {
    abrirWhatsapp();
    return;
  }
  try {
    await copyTextToClipboard(codigo.value);
  } catch {
    // Sem o código na mão, abrir o WhatsApp a deixaria sem o que colar.
    naoCopiou.value = true;
    copiou.value = true;
    return;
  }
  copiou.value = true;
  abrirWhatsapp();
};
useEventListener(document, 'visibilitychange', () => {
  if (!document.hidden && copiou.value) voltouDoWhatsapp.value = true;
});
watch(codigo, () => {
  copiou.value = false;
  voltouDoWhatsapp.value = false;
});

const tituloNoCelular = computed(() => {
  if (semCodigo.value) return 'SEM_CODIGO.TITULO';
  return naoCopiou.value ? 'CODIGO.TITULO_DIGITE' : 'CODIGO.TITULO_CELULAR';
});
const botaoDoCodigo = computed(() => {
  if (naoCopiou.value) return 'CODIGO.ABRIR';
  return voltouDoWhatsapp.value ? 'CODIGO.COPIAR_DE_NOVO' : 'CODIGO.COPIAR';
});

const fala = computed(() => {
  if (terminando.value) return texto('TERMINANDO.FALA');
  if (bloqueado.value) return texto('BLOQUEADO.FALA');
  if (motivoNosso.value) return texto('NOSSO_LADO.FALA');
  if (entrouOutro.value) return texto('ENTROU_OUTRO.FALA');
  if (tela.value === 'outra-pessoa') return texto('OUTRA_PESSOA.FALA');
  if (tela.value === 'preso') return texto('EM_USO.FALA');
  if (!comum.value) return texto(`${parou.value}.FALA`);
  if (semCodigo.value && !props.noCelular) return texto('QR.FALA_SEM_CODIGO');
  if (semCodigo.value)
    return texto(`SEM_CODIGO.FALA${insistiu.value ? '_DE_NOVO' : ''}`);
  if (naoCopiou.value) return texto('CODIGO.FALA_NAO_COPIOU');
  if (voltouDoWhatsapp.value && modo.value !== 'aviso')
    return texto('CODIGO.FALA_JA_COLOU');
  if (modo.value === 'aviso') return texto('AVISO.FALA');
  if (trocou.value) return texto('FALA_VENCEU');
  if (modo.value === 'codigo') return texto('CODIGO.FALA');
  if (props.voltou) return texto('FALA_DE_VOLTA', { nome: props.nome });
  return texto(props.noCelular ? 'CODIGO.FALA_CELULAR' : 'QR.FALA');
});
watch(fala, agora => emit('fala', agora), { immediate: true });

const CODIGO =
  'grid min-h-[5.25rem] place-items-center rounded-xl bg-n-slate-3 px-4 py-4 text-center font-mono text-4xl font-bold tracking-[0.08em] text-n-slate-12 max-md:baixa:min-h-16 max-md:baixa:py-3 md:baixa:min-h-[4.75rem]';
const CARTAO =
  'rounded-2xl border border-n-weak bg-n-solid-1 p-6 shadow-sm dark:border-n-strong dark:bg-n-solid-2 md:baixa:px-6 md:baixa:py-4';
</script>

<template>
  <div>
    <template v-if="terminando">
      <TituloDaCena>{{ texto('TERMINANDO.TITULO') }}</TituloDaCena>
      <EsperaDaCena class="mt-2" :texto="texto('TERMINANDO.ESPERA')" />
    </template>

    <template v-else-if="bloqueado">
      <TituloDaCena>{{ texto('BLOQUEADO.TITULO') }}</TituloDaCena>
      <p class="mb-0 mt-2 max-w-[38rem] text-base text-n-slate-11">
        <template v-if="ate">
          {{ texto('BLOQUEADO.ATE', { quando: ate }) }}
        </template>
        {{ texto('BLOQUEADO.TEXTO') }}
      </p>
      <AcaoDaCena>
        <Button
          lg
          class="!rounded-xl font-semibold"
          :label="texto('USAR_OUTRO_NUMERO')"
          @click="emit('outro')"
        />
      </AcaoDaCena>
    </template>

    <template v-else-if="motivoNosso">
      <TituloDaCena>
        {{
          texto(
            tela === 'preparando'
              ? 'NOSSO_LADO.PREPARANDO'
              : 'NOSSO_LADO.TITULO'
          )
        }}
      </TituloDaCena>
      <p class="mb-0 mt-2 max-w-[38rem] text-base text-n-slate-11">
        {{
          texto(
            tela === 'preparando'
              ? 'NOSSO_LADO.PREPARANDO_TEXTO'
              : 'NOSSO_LADO.TEXTO'
          )
        }}
      </p>
      <AcaoDaCena>
        <Button
          v-if="daParaTentar"
          lg
          class="!rounded-xl font-semibold"
          icon="i-lucide-refresh-cw"
          :label="texto('NOSSO_LADO.BOTAO')"
          :is-loading="conexao.isReconnecting.value"
          @click="conexao.tapReconnect()"
        />
        <PedirAoSuporte
          v-else
          principal
          :motivo="motivoNosso"
          :caixa="inbox"
          :rotulo="texto('NOSSO_LADO.SUPORTE')"
        />
      </AcaoDaCena>
      <PedirAoSuporte
        v-if="daParaTentar"
        class="mt-3"
        :motivo="motivoNosso"
        :caixa="inbox"
        :rotulo="texto('NOSSO_LADO.SUPORTE')"
      />
      <OpcaoDaCena
        baixa
        class="mt-6 max-md:baixa:mt-4"
        icone="i-lucide-badge-check"
        :titulo="texto('OFICIAL.OPCAO')"
        :texto="texto('OFICIAL.OPCAO_TEXTO')"
        @click="emit('oficial')"
      />
    </template>

    <template v-else-if="entrouOutro">
      <TituloDaCena>{{ texto('ENTROU_OUTRO.TITULO') }}</TituloDaCena>
      <p class="mb-0 mt-2 max-w-[40rem] text-base text-n-slate-11">
        {{ texto('ENTROU_OUTRO.TEXTO', { numero }) }}
      </p>
      <AcaoDaCena>
        <Button
          lg
          class="!rounded-xl font-semibold"
          :label="texto('ENTROU_OUTRO.BOTAO')"
          :is-loading="conexao.isReconnecting.value"
          @click="conexao.tapReconnect()"
        />
      </AcaoDaCena>
      <LinkDaCena
        class="mt-3"
        :rotulo="texto('USAR_OUTRO_NUMERO')"
        @click="emit('outro')"
      />
    </template>

    <template v-else-if="tela === 'outra-pessoa'">
      <TituloDaCena>
        {{
          conexao.otherPerson.value
            ? texto('OUTRA_PESSOA.COM_NOME', {
                nome: conexao.otherPerson.value,
              })
            : texto('OUTRA_PESSOA.SEM_NOME')
        }}
      </TituloDaCena>
      <EsperaDaCena class="mt-2" :texto="texto('OUTRA_PESSOA.ESPERA')" />
      <LinkDaCena
        class="mt-3"
        :rotulo="texto('USAR_OUTRO_NUMERO')"
        @click="emit('outro')"
      />
    </template>

    <CenaEmUso
      v-else-if="tela === 'preso'"
      :numero="inbox.waha_phone_number || inbox.name"
      :onde="PRESO[conexao.blockReason.value] || 'PRESO'"
      @trocar="emit('outro')"
    />

    <!-- Venceu vezes seguidas sem ninguém ler, ou não sai do lugar. -->
    <template v-else-if="!comum">
      <TituloDaCena>{{ texto(`${parou}.TITULO`) }}</TituloDaCena>
      <p class="mb-0 mt-2 text-base text-n-slate-11">
        {{ texto(`${parou}.TEXTO`) }}
      </p>
      <AcaoDaCena>
        <Button
          lg
          class="!rounded-xl font-semibold"
          icon="i-lucide-refresh-cw"
          :label="texto(`${parou}.BOTAO`)"
          :is-loading="conexao.isReconnecting.value"
          @click="conexao.tapReconnect()"
        />
      </AcaoDaCena>
      <PedirAoSuporte
        v-if="parou === 'DEMORANDO'"
        class="mt-3"
        motivo="NAO_CONECTA"
        :caixa="inbox"
        :rotulo="texto('NOSSO_LADO.SUPORTE')"
      />
    </template>

    <template v-else-if="modo === 'aviso'">
      <TituloDaCena>
        {{ texto(naoCopiou ? 'CODIGO.TITULO_DIGITE' : 'AVISO.TITULO') }}
      </TituloDaCena>
      <p
        v-if="!cola"
        class="mb-0 mt-6 max-md:baixa:mt-4 md:mt-8 md:baixa:mt-4"
        :class="CODIGO"
        data-codigo
      >
        {{ codigo || '\u00a0' }}
      </p>
      <PassosDaCena
        class="mt-6 max-md:baixa:mt-4 md:mt-8 md:baixa:mt-4"
        :passos="passosDoAviso"
      />
      <EsperaDaCena
        v-if="!noCelular"
        class="mt-6 md:baixa:mt-3"
        :texto="texto('CODIGO.ESPERA')"
      />
      <LinkDaCena
        class="mt-3 max-md:baixa:mt-1"
        :rotulo="texto(noCelular ? 'VOLTAR_AO_CODIGO' : 'VOLTAR_AO_QR')"
        @click="modo = 'qr'"
      />
    </template>

    <template v-else-if="noCelular">
      <TituloDaCena>
        {{ texto(tituloNoCelular) }}
      </TituloDaCena>
      <p class="mb-0 flex items-center gap-3 text-base text-n-slate-11">
        {{ texto('PARA', { numero }) }}
        <LinkDaCena :rotulo="texto('TROCAR')" @click="emit('trocar')" />
      </p>
      <template v-if="!semCodigo">
        <p
          class="mb-0 mt-3"
          :class="[CODIGO, { 'motion-safe:animate-pulse': !codigo }]"
          role="status"
          data-codigo
        >
          <span v-if="codigo">{{ codigo }}</span>
          <span v-else class="font-sans text-base font-normal tracking-normal">
            {{ texto('CODIGO.PREPARANDO') }}
          </span>
        </p>
        <LinkDaCena
          v-if="voltouDoWhatsapp"
          class="mt-3"
          :rotulo="texto('CODIGO.NAO_CHEGOU')"
          @click="modo = 'aviso'"
        />
        <p v-else class="mb-0 mt-3 text-base text-n-slate-11">
          {{ texto(cola ? 'CODIGO.DICA' : 'CODIGO.DICA_DIGITE') }}
        </p>
      </template>
      <PedirAoSuporte
        v-else-if="insistiu"
        class="mt-3"
        motivo="NAO_CONECTA"
        :caixa="inbox"
        :rotulo="texto('NOSSO_LADO.SUPORTE')"
      />
      <OpcaoDaCena
        baixa
        class="mt-6 max-md:baixa:mt-4"
        icone="i-lucide-badge-check"
        :titulo="texto('OFICIAL.OPCAO')"
        :texto="texto('OFICIAL.OPCAO_TEXTO')"
        @click="emit('oficial')"
      />
    </template>

    <template v-else-if="modo === 'codigo'">
      <TituloDaCena>{{ texto('CODIGO.TITULO') }}</TituloDaCena>
      <p class="mb-0 flex items-center gap-3 text-base text-n-slate-11">
        {{ texto('PARA', { numero }) }}
        <LinkDaCena :rotulo="texto('TROCAR')" @click="emit('trocar')" />
      </p>
      <div class="mt-3" :class="CARTAO">
        <p
          class="mb-6 md:baixa:mb-4"
          :class="[CODIGO, { 'motion-safe:animate-pulse': !codigo }]"
          role="status"
          data-codigo
        >
          <span v-if="codigo">{{ codigo }}</span>
          <span v-else class="font-sans text-base font-normal tracking-normal">
            {{ texto('CODIGO.PREPARANDO') }}
          </span>
        </p>
        <PassosDaCena :passos="passosDoCodigo" />
        <EsperaDaCena
          class="mt-6 md:baixa:mt-3"
          :texto="texto('CODIGO.ESPERA')"
        />
      </div>
      <p class="mb-0 mt-3 flex flex-wrap gap-x-6">
        <LinkDaCena
          :rotulo="texto('CODIGO.NAO_CHEGOU')"
          @click="modo = 'aviso'"
        />
        <LinkDaCena :rotulo="texto('VOLTAR_AO_QR')" @click="modo = 'qr'" />
      </p>
    </template>

    <template v-else>
      <TituloDaCena>{{ texto('QR.TITULO') }}</TituloDaCena>
      <div
        class="mt-8 grid grid-cols-[auto_1fr] items-center gap-8 md:baixa:mt-4"
        :class="CARTAO"
      >
        <div
          class="grid size-[16.5rem] place-items-center rounded-2xl border border-n-weak bg-white p-4 md:baixa:size-60"
          data-qr
        >
          <img
            v-if="qrDataUrl"
            :src="qrDataUrl"
            :alt="texto('QR.IMAGEM')"
            class="size-full"
          />
          <span
            v-else
            class="i-lucide-loader-circle size-8 text-[#60646c] motion-safe:animate-spin"
            aria-hidden="true"
          />
        </div>
        <div class="min-w-0">
          <PassosDaCena :passos="passosDoQr" />
          <div class="mt-3 flex flex-wrap items-center gap-x-6">
            <EsperaDaCena
              :texto="texto(qrDataUrl ? 'QR.ESPERA' : 'CODIGO.PREPARANDO')"
            />
            <LinkDaCena
              v-if="!semCodigo"
              :rotulo="texto('QR.NAO_CONSEGUI')"
              @click="modo = 'codigo'"
            />
            <!-- O código também não veio: o suporte. -->
            <PedirAoSuporte
              v-else
              motivo="NAO_CONECTA"
              :caixa="inbox"
              :rotulo="texto('NOSSO_LADO.SUPORTE')"
            />
          </div>
          <OpcaoDaCena
            baixa
            class="mt-3"
            icone="i-lucide-badge-check"
            :titulo="texto('OFICIAL.OPCAO')"
            :texto="texto('OFICIAL.OPCAO_TEXTO')"
            @click="emit('oficial')"
          />
        </div>
      </div>
    </template>

    <AcaoDaCena v-if="noCelular && comum && !terminando">
      <Button
        v-if="semCodigo"
        lg
        class="!rounded-xl font-semibold"
        icon="i-lucide-refresh-cw"
        :label="texto('SEM_CODIGO.BOTAO')"
        @click="tentarCodigo"
      />
      <Button
        v-else
        lg
        class="!rounded-xl font-semibold"
        :icon="naoCopiou ? '' : 'i-lucide-copy'"
        :disabled="!codigo"
        :label="texto(botaoDoCodigo)"
        @click="copiarEAbrir"
      />
    </AcaoDaCena>
  </div>
</template>
