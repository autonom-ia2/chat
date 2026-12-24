<script setup>
import { computed, nextTick, onMounted, ref, toRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import AutonomiaChannelsAPI from 'dashboard/api/autonomia/channels';
import JornadaAPI from 'dashboard/api/autonomia/jornada';
import { useSeguroDoCliente } from '../../composables/useSeguroDoCliente';
import { FALTA, preferidos } from '../../utils/seguroDoCliente';
import { TIPO_CANAL, tipoDoCanal, trocaNoCanal } from '../../utils/canais';
import { CONFIRMAR_DE_NOVO } from '../../utils/confirmarDeNovo';
import { esquecerVolta } from '../../utils/voltaAoAgente';
import { quandoDoAgente } from '../../utils/pagina';
import DialogoAcao from '../pagina/DialogoAcao.vue';
import OpcaoDoSeguro from './OpcaoDoSeguro.vue';

// #4066 — a opção na página do agente, com "Colocar no {canal}": com um canal só para escolher (o WhatsApp vem
// primeiro, #4147), uma confirmação e pronto (o mesmo pedido da gaveta de onde e quando, uma transação no servidor). Nos outros casos (mais de um, robô
// de outro sistema, agente parado, leitura das caixas que falhou, conta sem a Fase 2), a gaveta de sempre (`escolherCanal`).
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
  // A leitura das caixas (useCanaisDoAgente): todas, e as em que ele atende agora.
  canais: { type: Array, default: () => [] },
  atuais: { type: Array, default: () => [] },
  // Dá para trocar de canal direto daqui (Fase 2, agente ligado e leitura completa).
  trocaDireta: { type: Boolean, default: false },
});

const emit = defineEmits(['testar', 'escolherCanal', 'mudouOnde']);

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const NS = 'AGENTS.JORNADA.SEGURO_DO_CLIENTE.COLOCAR';
const { seguro, falta, podeResolver, alternar, irResolver } =
  useSeguroDoCliente(toRef(props, 'agente'));
const opcao = ref(null);
const dialogo = ref(null);

// A leitura feita ao confirmar vale até a página trazer outra.
const relidos = ref(null);
const canaisAgora = computed(() => relidos.value ?? props.canais);
watch(
  () => props.canais,
  () => {
    relidos.value = null;
  }
);

const possiveis = computed(() => preferidos(seguro.value?.canais || []));
const alvo = computed(() => {
  if (!props.trocaDireta) return null;
  const ids = possiveis.value.map(({ id }) => id);
  const livres = canaisAgora.value.filter(
    canal =>
      ids.includes(canal.inbox_id) &&
      canal.alcanca !== false &&
      tipoDoCanal(canal, props.agente.id) !== TIPO_CANAL.EXTERNO
  );
  return livres.length === 1 ? livres[0] : null;
});
const nomeDoAlvo = computed(
  () =>
    alvo.value?.name ||
    (possiveis.value.length === 1 ? possiveis.value[0].nome : '')
);
const troca = computed(() =>
  alvo.value
    ? trocaNoCanal(canaisAgora.value, alvo.value.inbox_id, props.agente.id)
    : null
);
const confirmacao = computed(() => {
  const valores = {
    nome: props.nome,
    canal: nomeDoAlvo.value,
    outro: troca.value?.nome,
    atual: props.atuais.map(canal => canal.name).join(', '),
  };
  const sai = valores.atual ? '_SAI' : '';
  return troca.value
    ? {
        titulo: t(`${NS}.TITULO_TROCA`, valores),
        texto: t(`${NS}.TEXTO_TROCA${sai}`, valores),
        extra: troca.value.ultimaCaixa
          ? t(`${NS}.OUTRO_SEM_CANAL`, valores)
          : '',
        confirmar: t(`${NS}.CONFIRMAR_TROCA`, valores),
      }
    : {
        titulo: t(`${NS}.TITULO`, valores),
        texto: t(`${NS}.TEXTO${sai}`, valores),
        extra: '',
        confirmar: t(`${NS}.CONFIRMAR`, valores),
      };
});

// #4147: quem acabou de conectar um canal volta com ele no endereço (CanalPronto), e a confirmação de colocar o agente ali
// abre sozinha quando a leitura das caixas chega. Decide nessa hora e esquece: mais tarde, a janela apareceria do nada.
const conectado = ref(null);
watch(
  () => Boolean(conectado.value && canaisAgora.value.length),
  async leu => {
    if (!leu) return;
    await nextTick();
    const abre =
      alvo.value?.inbox_id === conectado.value &&
      falta.value === FALTA.CANAL &&
      props.podeGerenciar;
    conectado.value = null;
    if (abre) dialogo.value?.abrir();
  }
);

const resolver = () => {
  conectado.value = null;
  if (falta.value !== FALTA.CANAL) irResolver();
  else if (alvo.value) dialogo.value?.abrir();
  else emit('escolherCanal');
};

// Quem atende no canal pode ter mudado com a janela aberta: a pessoa só tira de lá o agente cujo nome ela leu.
const colocar = async () => {
  const sai = troca.value?.agenteId;
  const { data } = await JornadaAPI.canaisOcupados();
  relidos.value = data.payload;
  if (!alvo.value) {
    dialogo.value?.fechar();
    emit('escolherCanal');
    return CONFIRMAR_DE_NOVO;
  }
  if (troca.value && troca.value.agenteId !== sai) return CONFIRMAR_DE_NOVO;
  return AutonomiaChannelsAPI.ondeAtende(props.agente.id, {
    primeiroInboxId: alvo.value.inbox_id,
    areaInboxIds: null,
    responseWindow: quandoDoAgente(props.agente),
  });
};

const colocou = async () => {
  emit('mudouOnde');
  await nextTick();
  opcao.value?.focar();
};

// De volta de trazer os seguros ou de conectar um canal (useVoltaAoAgente): a página abre na opção, uma vez só.
onMounted(async () => {
  esquecerVolta();
  if (route.query?.opcao !== 'seguro') return;
  const { opcao: _, conectou, ...resto } = route.query;
  conectado.value = Number(conectou) || null;
  await nextTick();
  opcao.value?.focar();
  router.replace({ query: resto });
});
</script>

<template>
  <OpcaoDoSeguro
    v-if="seguro"
    ref="opcao"
    :nome="nome"
    :seguro="seguro"
    :falta="falta"
    :pode-gerenciar="podeGerenciar"
    :pode-resolver="podeResolver"
    :canal="nomeDoAlvo"
    :atuais="atuais"
    @alternar="alternar"
    @resolver="resolver"
    @testar="emit('testar', $event)"
  />
  <DialogoAcao
    v-if="seguro && podeGerenciar"
    ref="dialogo"
    :titulo="confirmacao.titulo"
    :texto="confirmacao.texto"
    :extra="confirmacao.extra"
    :confirmar="confirmacao.confirmar"
    :rotulo-carregando="t(`${NS}.COLOCANDO`)"
    :erro-titulo="t(`${NS}.ERRO`, { nome, canal: nomeDoAlvo })"
    :erro-garantia="t('AGENTS.JORNADA.PAGINA.ONDE.ERRO_GARANTIA')"
    :executar="colocar"
    @confirmado="colocou"
  />
</template>
