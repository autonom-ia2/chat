<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  provide,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAccount } from 'dashboard/composables/useAccount';
import { useOcuparCantoDaBolinha } from 'dashboard/components/autonomia/guide/cantoDaBolinha';
import { useTelaComGuia } from 'dashboard/components/autonomia/guide/telaComGuia';
import Button from 'dashboard/components-next/button/Button.vue';
import BarraDoGuia from './BarraDoGuia.vue';
import { chaveNoTexto, semChaves } from './chave/usePassoDaChave';
import CenaAgente from './CenaAgente.vue';
import CenaDeTexto from './CenaDeTexto.vue';
import CenaDuvida from './CenaDuvida.vue';
import CenaEmpresa from './CenaEmpresa.vue';
import CenaFunil from './CenaFunil.vue';
import CenaLoja from './CenaLoja.vue';
import CenaMontado from './CenaMontado.vue';
import ConectarWhatsapp from './conectar/ConectarWhatsapp.vue';
import { ondeEstaOWhatsapp } from './conectar/ondeEstaOWhatsapp';
import LogoDaEmpresa from './LogoDaEmpresa.vue';
import PonteiroDoGuia from './PonteiroDoGuia.vue';
import { tempoDeLeitura } from './leitura';
import { mostrarNoMenu } from './menuQueNasce';
import { useMontagem } from './useMontagem';

// #4087 — o primeiro acesso: o Guia chega sabendo quem é a empresa e monta a
// conta na frente da pessoa. As cenas passam sozinhas, no tempo de ler; tocar
// na tela para, e falar ou escrever muda o que estiver nela.
const emit = defineEmits(['sozinha']);

const { t } = useI18n();
const store = useStore();
const { currentAccount } = useAccount();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.${chave}`, dados || {});

// A cena de conectar e o lugar do botão dela, no celular.
const conectando = ref(null);
const falaDeConectar = ref('');
const acaoNoPainel = ref(null);
provide('acaoNoPainel', acaoNoPainel);

const {
  cena,
  empresa,
  candidatas,
  montado,
  caixaDoTeste,
  falas,
  ensaiando,
  revendo,
  pensando,
  conversa,
  naoAbriu,
  respondeu,
  voltou,
  andaSozinha,
  comecar,
  seguir,
  falar,
  naoEhMinha,
  escolher,
  rever,
  conectar,
  esquecerConversa,
} = useMontagem({
  aoDesistir: () => emit('sozinha'),
  ondeConectou: async () => {
    await store.dispatch('inboxes/get');
    return Boolean(ondeEstaOWhatsapp(store.getters['inboxes/getInboxes']));
  },
  aoLevar: async resposta => {
    conectando.value?.levar(resposta);
    // A fala da tela nova chega primeiro; a resposta dele vale mais.
    await nextTick();
  },
});

const raiz = ref(null);
const palco = ref(null);
const barra = ref(null);
const alvo = ref(null);
const maisAlta = ref(false);
const larguraDoMenu = ref(0);
const virando = ref(false);
const pausada = ref(false);
const seguindo = ref(false);

const FOLGA = 2000;
const VIRADA = 900;
const NO_AZUL = ['abrindo', 'lendo', 'empresa', 'duvida', 'nada'];
const NO_MENU = {
  funil: [['CRM'], 'CRM'],
  loja: [['CRM', 'Settings'], 'Settings'],
  agente: [['CRM', 'Settings', 'Agents'], 'Agents'],
  montado: [['CRM', 'Settings', 'Agents']],
  conectar: [['CRM', 'Settings', 'Agents']],
};
const COM_CONVERSAS = [
  ['Conversation', 'CRM', 'Settings', 'Agents'],
  'Conversation',
];

const azul = computed(() => NO_AZUL.includes(cena.value));
const nome = computed(
  () => store.getters.getCurrentUser?.name?.trim().split(' ')[0] || ''
);
const nomeDaEmpresa = computed(
  () => empresa.value?.nome || currentAccount.value?.name || ''
);

const falaDaCena = computed(() => {
  if (revendo.value) return texto('MONTADO.REVER');
  const quem = { nome: nome.value };
  switch (cena.value) {
    case 'lendo':
      return respondeu.value
        ? texto('LENDO.FALA_DEPOIS')
        : texto('EMPRESA.FALA', quem);
    case 'empresa':
      return texto(
        respondeu.value ? 'EMPRESA.FALA_DEPOIS' : 'EMPRESA.FALA',
        quem
      );
    case 'duvida':
      return texto(
        candidatas.value.length > 1 ? 'DUVIDA.FALA' : 'DUVIDA.FALA_UMA',
        quem
      );
    case 'nada':
      if (!naoAbriu.value) return texto('NADA.FALA');
      if (naoAbriu.value.deNovo) return texto('NADA.AINDA_NAO_ABRIU');
      return texto(
        naoAbriu.value.qual === 'cnpj'
          ? 'NADA.CNPJ_NAO_ABRIU'
          : 'NADA.SITE_NAO_ABRIU'
      );
    case 'funil':
      return texto('FUNIL.FALA', {
        cliente: montado.value.funil.exemplo?.cliente,
      });
    case 'loja':
      return texto(
        montado.value.horario?.do_site
          ? 'LOJA.FALA_DO_SITE'
          : 'LOJA.FALA_SUGESTAO'
      );
    case 'agente':
      return texto('AGENTE.FALA', { agente: montado.value.agente.nome });
    case 'montado':
      return texto(
        voltou.value ? 'MONTADO.FALA_DE_VOLTA' : 'MONTADO.FALA',
        quem
      );
    case 'conectar':
      return falaDeConectar.value;
    default:
      return '';
  }
});
const fala = computed(() => {
  if (!conversa.value) return falaDaCena.value;
  return conversa.value.guia ?? texto('NAO_ENTENDI');
});

const status = computed(() => {
  if (pensando.value) return texto('STATUS.PENSANDO');
  if (cena.value === 'lendo') return texto('STATUS.LENDO');
  if (!andaSozinha.value) return '';
  if (pausada.value && !seguindo.value) return texto('STATUS.ESPERANDO');
  return texto(
    cena.value === 'agente' ? 'STATUS.ENSAIANDO' : 'STATUS.MONTANDO'
  );
});
const trabalhando = computed(
  () => pensando.value || seguindo.value || !pausada.value
);

let relogio = null;
let daVirada = null;
let desde = 0;

const parar = () => {
  if (!andaSozinha.value) return;
  pausada.value = true;
  clearTimeout(relogio);
};

const avancar = async aindaVale => {
  seguindo.value = true;
  await seguir(aindaVale);
  seguindo.value = false;
};

// A cena terminou de se montar: passa para a próxima depois do tempo de ler.
const terminouDeMontar = async () => {
  if (!andaSozinha.value || pausada.value) return;
  await nextTick();
  const ler = tempoDeLeitura(`${palco.value?.innerText} ${fala.value}`);
  const falta = Math.max(ler - (Date.now() - desde), 0) + FOLGA;
  relogio = setTimeout(() => avancar(() => !pausada.value), falta);
};

const tocou = evento => {
  if (!evento.target.closest('button, a')) parar();
};

// Cena mais alta que a tela: rola até a peça antes de o ponteiro ir, com um
// respiro embaixo para ele não parar em cima do texto.
const apontar = async destino => {
  const { scrollHeight, clientHeight } = palco.value || {};
  if (scrollHeight > clientHeight) maisAlta.value = true;
  await nextTick();
  destino.el?.scrollIntoView?.({ block: 'nearest' });
  alvo.value = destino;
};

const dizer = conteudo => {
  parar();
  const { tela, temOficial, noCelular } = conectando.value || {};
  // A chave colada aqui vai para o campo dela. Fora de hora, não sai daqui: o
  // Guia só fica sabendo que era uma chave.
  const chave = chaveNoTexto(conteudo);
  if (chave && conectando.value?.colar(chave)) return;
  falar(
    semChaves(conteudo, texto('CHAVE.NO_TEXTO')),
    tela && { tela, oficial: temOficial, no_celular: noCelular }
  );
};

const ouvirACena = dita => {
  falaDeConectar.value = dita;
  esquecerConversa();
};
watch(
  () => conectando.value?.tela,
  () => palco.value?.scrollTo?.({ top: 0 })
);

const medirMenu = () => {
  const lugar = raiz.value?.getBoundingClientRect();
  if (!lugar) return;
  larguraDoMenu.value = Math.max(lugar.left, window.innerWidth - lugar.right);
};

watch(cena, (nova, anterior) => {
  clearTimeout(relogio);
  desde = Date.now();
  // Quem está escrevendo ou falando não é apressado pela cena nova.
  pausada.value = Boolean(barra.value?.ocupada());
  alvo.value = null;
  maisAlta.value = false;
  palco.value?.scrollTo?.({ top: 0 });
  mostrarNoMenu(...(NO_MENU[nova] || [[]]));
  // Ela vai responder: no computador, o campo já recebe o que for digitado.
  if (nova === 'nada' && !window.matchMedia?.('(pointer: coarse)')?.matches) {
    barra.value?.focar();
  }
  // O azul encolhe até virar o menu.
  if (NO_AZUL.includes(anterior) && !azul.value) {
    medirMenu();
    virando.value = true;
    clearTimeout(daVirada);
    daVirada = setTimeout(() => {
      virando.value = false;
    }, VIRADA);
  }
});

// As etiquetas novas já aparecem no resto do painel.
watch(montado, (agora, antes) => {
  if (agora && !antes) store.dispatch('labels/get');
});

useOcuparCantoDaBolinha(computed(() => true));
useTelaComGuia();
mostrarNoMenu([]);
onMounted(comecar);
onBeforeUnmount(() => {
  clearTimeout(relogio);
  clearTimeout(daVirada);
  mostrarNoMenu(null);
});
</script>

<template>
  <section
    ref="raiz"
    class="relative h-full w-full min-w-0 flex-1 overflow-hidden bg-n-surface-1"
    :style="{ '--largura-do-menu': `${larguraDoMenu}px` }"
  >
    <div
      v-if="azul || virando"
      aria-hidden="true"
      class="fixed start-0 top-0 z-50 overflow-hidden bg-n-heroi transition-[width,height] duration-[900ms] ease-in-out motion-safe:animate-fade-in motion-reduce:transition-none"
      :class="
        azul
          ? 'h-full w-full'
          : 'h-14 w-full md:h-full md:w-[var(--largura-do-menu)]'
      "
    >
      <span
        class="absolute -end-28 -top-28 size-80 rounded-full border-[3rem] border-n-brand opacity-[0.14] md:-end-40 md:-top-60 md:size-[40rem] md:border-[5rem]"
      />
      <span
        class="absolute -bottom-10 end-28 size-60 rounded-full border-[2rem] border-white opacity-5 md:-bottom-48 md:end-60 md:size-[25rem] md:border-[3.5rem]"
      />
    </div>

    <div
      v-if="cena !== 'abrindo'"
      class="flex flex-col max-md:fixed max-md:inset-0 max-md:z-50"
      :class="[
        azul ? 'md:fixed md:inset-0 md:z-50' : 'md:absolute md:inset-0',
        { 'max-md:bg-n-surface-1': !azul && !virando, 'md:z-50': virando },
      ]"
    >
      <p
        v-if="!azul"
        class="mb-0 flex h-14 shrink-0 items-center gap-2 border-b border-n-weak bg-n-background px-4 text-base font-semibold text-n-slate-12 md:hidden"
        :class="{ 'opacity-0': virando }"
      >
        <LogoDaEmpresa
          :nome="nomeDaEmpresa"
          :site="empresa?.site"
          class="size-8 rounded-lg text-[0.8125rem]"
        />
        <span class="truncate">{{ nomeDaEmpresa }}</span>
      </p>

      <!-- Tocar em qualquer ponto da cena só para o relógio; pelo teclado, o
        campo do Guia faz o mesmo ao receber o foco. -->
      <div
        ref="palco"
        class="flex min-h-0 flex-1 scroll-pb-14 overflow-y-auto px-4 py-6 transition-opacity duration-300 motion-reduce:transition-none md:p-8 md:baixa:py-5 max-md:baixa:py-4"
        :class="{ 'opacity-0': virando }"
        @click="tocou"
      >
        <div
          class="m-auto w-full max-w-[50rem] md:baixa:max-w-[57.5rem]"
          :class="{ 'pb-10': maisAlta }"
        >
          <CenaDeTexto
            v-if="cena === 'lendo'"
            key="lendo"
            :titulo="texto('LENDO.TITULO')"
            :texto="texto('LENDO.TEXTO')"
          />
          <CenaDeTexto
            v-else-if="cena === 'nada'"
            key="nada"
            :titulo="texto('NADA.TITULO')"
            :texto="texto('NADA.TEXTO')"
          />
          <CenaDuvida
            v-else-if="cena === 'duvida'"
            :candidatas="candidatas"
            @escolher="escolher"
            @nenhuma="naoEhMinha"
          />
          <CenaEmpresa
            v-else-if="cena === 'empresa'"
            :empresa="empresa"
            :parado="pausada"
            @pronta="terminouDeMontar"
            @nao-eh-minha="naoEhMinha"
          />
          <template v-else-if="montado && !virando">
            <CenaFunil
              v-if="cena === 'funil'"
              :funil="montado.funil"
              :parado="pausada || revendo"
              @pronta="terminouDeMontar"
              @apontar="apontar"
            />
            <CenaLoja
              v-else-if="cena === 'loja'"
              :horario="montado.horario"
              :etiquetas="montado.etiquetas"
              :parado="pausada || revendo"
              @pronta="terminouDeMontar"
              @apontar="apontar"
            />
            <CenaAgente
              v-else-if="cena === 'agente'"
              :agente="montado.agente"
              :empresa="nomeDaEmpresa"
              :falas="falas"
              :esperando="ensaiando"
              :parado="pausada || revendo"
              @pronta="terminouDeMontar"
              @apontar="apontar"
            />
            <ConectarWhatsapp
              v-else-if="cena === 'conectar'"
              ref="conectando"
              :nome="nome"
              :empresa="nomeDaEmpresa"
              :agente="montado.agente?.nome"
              :voltou="voltou"
              :em-teste="caixaDoTeste"
              @fala="ouvirACena"
              @conectou="mostrarNoMenu(...COM_CONVERSAS)"
            />
            <CenaMontado
              v-else
              :montado="montado"
              :ensaiou="falas.length > 0"
              @rever="rever"
              @conectar="conectar"
            />
          </template>
        </div>
      </div>

      <BarraDoGuia
        ref="barra"
        :fala="fala"
        :dito="conversa?.pessoa"
        :no-campo="cena === 'nada' ? naoAbriu?.dito : ''"
        :status="status"
        :trabalhando="trabalhando"
        :ocupado="pensando || cena === 'lendo'"
        :pode-sozinha="
          !['duvida', 'nada'].includes(cena) &&
          !['ligado', 'chave', 'colar'].includes(conectando?.tela)
        "
        :sem-campo="['numero', 'colar'].includes(conectando?.tela)"
        @falar="dizer"
        @mexeu="parar"
        @sozinha="emit('sozinha')"
      >
        <Button
          v-if="revendo"
          lg
          class="!rounded-xl font-semibold"
          :label="texto('ESTA_CERTO')"
          @click="avancar()"
        />
        <Button
          v-else-if="andaSozinha && pausada && !pensando"
          lg
          class="!rounded-xl font-semibold"
          :label="texto('CONTINUAR')"
          :is-loading="seguindo"
          @click="avancar()"
        />
        <Button
          v-else-if="cena === 'montado'"
          lg
          icon="i-lucide-arrow-right"
          trailing-icon
          class="!rounded-xl font-semibold md:!hidden"
          :label="texto('MONTADO.CONECTAR')"
          @click="conectar"
        />
        <div
          v-else-if="cena === 'conectar'"
          ref="acaoNoPainel"
          class="grid empty:hidden md:hidden"
        />
      </BarraDoGuia>

      <PonteiroDoGuia :alvo="alvo" :palco="palco" />
    </div>
  </section>
</template>
