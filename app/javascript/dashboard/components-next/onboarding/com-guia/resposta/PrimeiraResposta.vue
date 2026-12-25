<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import TituloDaCena from '../TituloDaCena.vue';
import ContaDaOpenAI from '../chave/ContaDaOpenAI.vue';
import CenaConectou from '../conectar/CenaConectou.vue';
import EsperaDaCena from '../conectar/EsperaDaCena.vue';
import LinkDaCena from '../conectar/LinkDaCena.vue';
import CenaConversa from './CenaConversa.vue';
import CenaLigado from './CenaLigado.vue';
import CenaOi from './CenaOi.vue';
import CenaOutras from './CenaOutras.vue';
import CenaPedirOi from './CenaPedirOi.vue';
import { useTeste } from './useTeste';

// Do WhatsApp conectado à primeira resposta (#4087): chega um "oi", o agente
// responde só a ele, e ela liga para todos.
const props = defineProps({
  canal: { type: Object, required: true },
  agente: { type: String, default: '' },
  empresa: { type: String, required: true },
  noCelular: { type: Boolean, default: false },
  // Já tinha conectado: não precisa ver de novo que deu certo.
  voltou: { type: Boolean, default: false },
});
// `naoChegou`: o endereço da Twilio precisa ser conferido.
const emit = defineEmits(['fala', 'naoChegou', 'verConversas']);

const { t } = useI18n();
const RAIZ = 'ONBOARDING_TRAIL.COM_GUIA';
const texto = chave => t(`${RAIZ}.RESPOSTA.${chave}`, { agente: props.agente });

const LER_O_CONECTOU = 2500;
const ESPERA_DO_GUIA = 40 * 1000;
const ESPERA_DO_OI = 60 * 1000;

const {
  estado,
  demorou,
  insistiu,
  ocupado,
  comecar,
  escolher,
  desfazer: desfazerOTeste,
  mandar,
  ligar,
  tentar,
} = useTeste(props.canal.id);

const viuOConectou = ref(props.voltou);
// Quem manda o "oi". qr: ela, do celular dela | pedir: outra pessoa | guia
const jeito = ref('');
const guiaFalhou = ref(false);
const oiDemorou = ref(false);
const copiou = ref(false);
const escolhendo = ref(false);
// Quantas vezes seguidas não deu para ligar.
const naoLigou = ref(0);
// Colou a chave na conversa, antes de tocar em ligar.
const trouxeAChave = ref(false);
const relogios = [];
let oDoGuiaDemorou = false;

const situacao = computed(() => estado.value.situacao);
const cena = computed(() => {
  if (!viuOConectou.value || !situacao.value) return 'conectou';
  if (situacao.value === 'sem_teste') return 'conectou';
  if (trouxeAChave.value) return 'chave';
  if (situacao.value !== 'esperando') return situacao.value;
  return escolhendo.value && estado.value.outras.length
    ? 'outras'
    : jeito.value;
});

// O "oi" do Guia não saiu ou não chegou: ela pede a alguém.
const desistir = () => {
  guiaFalhou.value = true;
  if (jeito.value === 'guia') jeito.value = 'pedir';
};
// Só tem o celular da empresa: o Guia manda; sem o número dele, ela pede a
// alguém.
const semCelular = async () => {
  if (!estado.value.guia_manda || guiaFalhou.value) {
    jeito.value = 'pedir';
    return;
  }
  jeito.value = 'guia';
  const resposta = await mandar();
  if (!resposta?.mandou) desistir();
  else {
    relogios.push(
      setTimeout(() => {
        oDoGuiaDemorou = true;
        if (situacao.value === 'esperando') desistir();
      }, ESPERA_DO_GUIA)
    );
  }
};

watch(cena, agora => {
  if (agora !== '') return;
  relogios.push(
    setTimeout(() => {
      oiDemorou.value = true;
    }, ESPERA_DO_OI)
  );
  if (props.noCelular) semCelular();
  else jeito.value = 'qr';
});

// Na Twilio, o "oi" que não chega costuma ser o endereço que faltou colar lá.
// Se outra mensagem chegou, ele está certo.
const podeSerOEndereco = computed(
  () =>
    props.canal.channel_type === INBOX_TYPES.TWILIO &&
    (oiDemorou.value || guiaFalhou.value) &&
    ['qr', 'pedir'].includes(cena.value) &&
    !estado.value.outras.length
);

const cliente = computed(() => {
  if (estado.value.pelo_toque) return '';
  if (jeito.value === 'qr') return texto('CONVERSA.VOCE');
  return jeito.value === 'guia' ? t(`${RAIZ}.AGENTE.CLIENTE`) : '';
});

const escolheu = async id => {
  await escolher(id);
  escolhendo.value = false;
};
const desfazer = async () => {
  naoLigou.value = 0;
  await desfazerOTeste();
  // O prazo do "oi" do Guia passou enquanto ela via a conversa errada.
  if (oDoGuiaDemorou && situacao.value === 'esperando') desistir();
};
const usarOutroCelular = () => {
  copiou.value = false;
  jeito.value = 'qr';
};
const ligarParaTodos = async () => {
  const resposta = await ligar();
  // Falta a chave: a cena dela já é a próxima.
  if (!resposta || (resposta.motivo && resposta.motivo !== 'falta_chave'))
    naoLigou.value += 1;
  else naoLigou.value = 0;
};
// A chave serviu. Se ela já tinha tocado em ligar, o servidor já ligou; senão,
// a tela continua de onde estava.
const comAChave = async () => {
  const eraOLimite = estado.value.limite;
  const pediuParaLigar = estado.value.situacao === 'chave' && !eraOLimite;
  await comecar();
  trouxeAChave.value = false;
  if (eraOLimite && situacao.value === 'respondendo') tentar();
  naoLigou.value = Number(pediuParaLigar && situacao.value === 'respondeu');
};
const conta = ref(null);
const falaDaChave = ref('');

const fala = computed(() => {
  switch (cena.value) {
    case 'chave':
      return falaDaChave.value;
    case 'qr':
      return texto('OI.FALA');
    case 'pedir':
      if (copiou.value) return texto('PEDIR.FALA_COPIOU');
      return texto(guiaFalhou.value ? 'PEDIR.FALA_NAO_CHEGOU' : 'PEDIR.FALA');
    case 'guia':
      return texto('GUIA.FALA');
    case 'outras':
      return texto('OUTRAS.FALA');
    case 'respondendo':
      if (insistiu.value) return texto('CONVERSA.FALA_INSISTIU');
      return texto(demorou.value ? 'CONVERSA.FALA_DEMORA' : 'CONVERSA.FALA');
    case 'respondeu':
      if (naoLigou.value > 1) return texto('CONVERSA.FALA_NAO_LIGOU_DE_NOVO');
      if (naoLigou.value) return texto('CONVERSA.FALA_NAO_LIGOU');
      return texto(
        estado.value.chave_propria
          ? 'CONVERSA.FALA_RESPONDEU'
          : 'CONVERSA.FALA_FALTA_CHAVE'
      );
    case 'ligado':
      return texto('LIGADO.FALA');
    default:
      return t(`${RAIZ}.CONECTAR.CONECTOU.FALA`);
  }
});
watch(fala, agora => emit('fala', agora), { immediate: true });

onMounted(() => {
  comecar();
  relogios.push(
    setTimeout(() => {
      viuOConectou.value = true;
    }, LER_O_CONECTOU)
  );
});
onBeforeUnmount(() => relogios.forEach(clearTimeout));

// Em que tela ela está, para o Guia entender o que ela diz.
const tela = computed(() => {
  if (cena.value === 'chave') return conta.value?.tela || 'chave';
  if (['conectou', 'ligado'].includes(cena.value)) return cena.value;
  return situacao.value === 'esperando' ? 'oi' : 'resposta';
});
const levar = ir => {
  if (ir === 'sem_celular' && situacao.value === 'esperando') semCelular();
};
// Quem já tem a chave cola antes de tocar em ligar: a chave é conferida e
// guardada, e quem liga é ela. -> a chave ficou aqui?
const colar = chave => {
  if (conta.value) {
    conta.value.colar(chave);
    return true;
  }
  if (situacao.value !== 'respondeu' || estado.value.chave_propria)
    return false;
  trouxeAChave.value = true;
  nextTick(() => conta.value?.colar(chave));
  return true;
};
defineExpose({ tela, levar, colar });
</script>

<template>
  <CenaConectou
    v-if="cena === 'conectou' || cena === ''"
    :canal="canal"
    :empresa="empresa"
    :segue="situacao !== 'sem_teste'"
    @ver-conversas="emit('verConversas')"
  />
  <ContaDaOpenAI
    v-else-if="cena === 'chave'"
    ref="conta"
    :agente="agente"
    :falta="estado.falta"
    :limite="estado.limite"
    @fala="falaDaChave = $event"
    @pronta="comAChave"
    @depois="emit('verConversas')"
  />
  <CenaLigado
    v-else-if="cena === 'ligado'"
    :agente="agente"
    :empresa="empresa"
    @ver-conversas="emit('verConversas')"
  />
  <CenaOutras
    v-else-if="cena === 'outras'"
    :outras="estado.outras"
    @escolher="escolheu"
    @nenhuma="escolhendo = false"
  />
  <CenaConversa
    v-else-if="situacao !== 'esperando'"
    :teste="estado"
    :agente="agente"
    :cliente="cliente"
    :demorou="demorou"
    :insistiu="insistiu || naoLigou > 1"
    :ocupado="ocupado"
    :canal="canal"
    @ligar="ligarParaTodos"
    @tentar="tentar"
    @desfazer="desfazer"
    @ver-conversas="emit('verConversas')"
  />
  <div v-else>
    <CenaOi
      v-if="cena === 'qr'"
      :link="estado.link"
      @sem-celular="semCelular"
    />
    <CenaPedirOi
      v-else-if="cena === 'pedir'"
      :link="estado.link"
      :mensagem="estado.texto"
      :no-celular="noCelular"
      :so-enviar="estado.outras.length > 0"
      @copiou="copiou = true"
      @voltar="usarOutroCelular"
    />
    <template v-else>
      <TituloDaCena>{{ texto('GUIA.TITULO') }}</TituloDaCena>
      <EsperaDaCena class="mt-2" :texto="texto('GUIA.ESPERA')" />
    </template>
    <LinkDaCena
      v-if="estado.outras.length"
      class="mt-3"
      :rotulo="texto('OUTRAS.CHEGOU')"
      @click="escolhendo = true"
    />
    <LinkDaCena
      v-if="podeSerOEndereco"
      data-nao-chegou
      class="mt-3"
      :rotulo="texto('PEDIR.NAO_CHEGOU')"
      @click="emit('naoChegou')"
    />
  </div>
</template>
