<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useMediaQuery } from '@vueuse/core';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { esquecerVolta } from 'dashboard/routes/dashboard/autonomia/agentes/utils/voltaAoAgente';
import {
  esquecerVoltaAoGuia,
  guardarVoltaAoGuia,
} from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/fimDaJornada';
import { ROTAS } from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/jornada';
import { useConectarPeloFacebook } from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/useConectarPeloFacebook';
import { useFacebookDisponivel } from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/useFacebookDisponivel';
import CenaAparelho from './CenaAparelho.vue';
import CenaDados from './CenaDados.vue';
import CenaEmUso from './CenaEmUso.vue';
import CenaFacebook from './CenaFacebook.vue';
import CenaNumero from './CenaNumero.vue';
import PrimeiraResposta from '../resposta/PrimeiraResposta.vue';
import {
  ESTADOS,
  estadoDoCanal,
} from 'dashboard/routes/dashboard/settings/inbox/canais/estadoDoCanal';
import { faltaOCadastro, ondeEstaOWhatsapp } from './ondeEstaOWhatsapp';

// Conectar o WhatsApp com o Guia (#4087): o do celular, pelo QR Code ou pelo
// código, é o caminho principal; o oficial, pelo Facebook, é uma linha na mesma
// tela. O que dá para resolver por dentro não vira tela.
const props = defineProps({
  nome: { type: String, default: '' },
  empresa: { type: String, default: '' },
  // O nome do agente, que responde ao "oi" depois de conectar.
  agente: { type: String, default: '' },
  // Voltou outro dia, com o canal criado e sem conectar.
  voltou: { type: Boolean, default: false },
  // A caixa do teste que ela deixou no meio.
  emTeste: { type: Number, default: null },
});
// `fala`: o que o Guia diz agora. `conectou`: o menu ganha as conversas.
const emit = defineEmits(['fala', 'conectou']);

const { t } = useI18n();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.CONECTAR.${chave}`, dados || {});
const router = useRouter();
const store = useStore();
const { accountId, accountScopedRoute } = useAccount();
const canais = useMapGetter('inboxes/getInboxes');
const eu = useMapGetter('getCurrentUser');
const noCelular = useMediaQuery('(max-width: 767px)');
const { temFacebook, foraDoAr } = useFacebookDisponivel();

// Voltou do formulário da Meta ou da Twilio.
esquecerVoltaAoGuia();
const inicio = ondeEstaOWhatsapp(canais.value, props.emTeste);
// numero | aparelho | em_uso | oficial | dados | conectou
const passo = ref(inicio?.passo || 'numero');
const canal = ref(inicio?.canal || null);
const modo = ref('qr');
const apagar = ref(false);
const telefone = ref('');
const preparando = ref(false);
const recusado = ref(false);
const falhas = ref(0);
const emUso = ref('');
// Uma frase que vale mais que a da cena, até ela mudar.
const recado = ref('');

const doCelular = computed(() =>
  canal.value?.channel_type === INBOX_TYPES.API ? canal.value : null
);
const cadastro = computed(() =>
  faltaOCadastro(canal.value) ? canal.value : null
);

// Cada pedido de código tem a sua vez: se ela mudou de tela ou de número
// enquanto ele era preparado, a escolha mais nova vale.
let vez = 0;
const largarOPreparo = () => {
  vez += 1;
  preparando.value = false;
};
const irPara = destino => {
  largarOPreparo();
  recado.value = '';
  apagar.value = false;
  passo.value = destino;
};
const voltarAoAparelho = () => {
  modo.value = 'qr';
  irPara(doCelular.value ? 'aparelho' : 'numero');
};

const trocar = () => {
  telefone.value = doCelular.value?.waha_phone_number || '';
  irPara('numero');
};
const comOutroNumero = () => {
  telefone.value = '';
  irPara('numero');
};

const sumiu = async () => {
  // A lista antiga diria que o canal ainda existe: se a busca falhar, repete.
  const atualizou = await store.dispatch('inboxes/get');
  if (atualizou === false) await store.dispatch('inboxes/get');
  // O canal continua lá: quem perdeu o acesso foi ela.
  if (canais.value.some(caixa => caixa.id === canal.value?.id)) {
    router.push(accountScopedRoute('home'));
    return;
  }
  canal.value = null;
  comOutroNumero();
};
const voltar = computed(() => {
  // No cadastro, o número que ela tem é o oficial: o campo é para outro.
  if (!doCelular.value)
    return texto(cadastro.value ? 'USAR_OUTRO_NUMERO' : 'VOLTAR_AO_NUMERO');
  return texto(noCelular.value ? 'VOLTAR_AO_CODIGO' : 'VOLTAR_AO_QR');
});

// Os canais que o Guia criou nesta visita. Quando um WhatsApp conecta, os que
// ficaram para trás saem, se nunca conectaram (`waha_sem_conversas` só vem para
// esses) e ninguém os arrumou. Antes disso, não: ela pode voltar ao primeiro
// número. O canal de antes fica sempre: pode ter agente e equipe.
const paraTras = new Set();
// O canal nasce com o número no nome, sem o "+".
const ninguemArrumou = ({ name, waha_phone_number: numero }) =>
  Boolean(numero) && [numero, numero.slice(1)].includes(name);
const deixarParaTras = conectado => {
  paraTras.delete(conectado);
  canais.value
    .filter(
      caixa =>
        paraTras.has(caixa.id) &&
        caixa.waha_sem_conversas &&
        ninguemArrumou(caixa)
    )
    .forEach(({ id }) => store.dispatch('inboxes/delete', id).catch(() => {}));
  paraTras.clear();
};

// Quem criou o canal atende por ele, como em Quem atende.
const entrarNaEquipe = async id => {
  try {
    const { data } = await InboxMembersAPI.show(id);
    if (data.payload?.length) return;
    // Só acrescenta: não tira quem outra pessoa pôs agora.
    await InboxMembersAPI.create({ inbox_id: id, user_ids: [eu.value.id] });
  } catch {
    // Quem administra a conta vê as conversas de qualquer jeito.
  }
};

// O horário da empresa, que o Guia já sabe, passa a valer neste WhatsApp.
const valerOHorario = id =>
  PrimeirosPassosAPI.pedir('conectou', { caixa: Number(id) }).catch(() => {});
if (inicio?.passo === 'conectou') valerOHorario(inicio.canal.id);

const conectou = async id => {
  const emDia = await store.dispatch('inboxes/get');
  // O oficial que demorou e chegou depois de outro número conectar: vale também,
  // e a tela dela não muda.
  if (passo.value === 'conectou') {
    entrarNaEquipe(id);
    valerOHorario(id);
    return;
  }
  const agora = canais.value.find(caixa => caixa.id === Number(id));
  if (agora) canal.value = agora;
  if (cadastro.value) {
    irPara('oficial');
    return;
  }
  // Canal que já existia e parou por outro motivo: a tela dele diz o que fazer.
  if (agora && estadoDoCanal(agora) === ESTADOS.PEDE_LOGIN) {
    router.push(
      accountScopedRoute('settings_inbox_show', { inboxId: Number(id) })
    );
    return;
  }
  // Sem a lista em dia, não dá para saber se alguém já arrumou o canal.
  if (emDia) deixarParaTras(Number(id));
  entrarNaEquipe(id);
  valerOHorario(id);
  irPara('conectou');
};

const facebook = useConectarPeloFacebook({
  foraDoAr: () => foraDoAr.value || !temFacebook.value,
  insistir: true,
  aoConectar: async id => {
    await conectou(id);
    facebook.recomecar();
  },
});
const temOficial = computed(
  () =>
    temFacebook.value &&
    !foraDoAr.value &&
    facebook.estado.value !== 'sem-facebook'
);
// Sem o Facebook, quem já tem o número na Meta ou na Twilio segue pelos dados.
const irParaOOficial = () => irPara(temOficial.value ? 'oficial' : 'dados');
watch(facebook.estado, estado => {
  // O número já é um canal oficial desta conta: segue com ele.
  if (estado === 'repetido' && facebook.canalDoNumero.value)
    conectou(facebook.canalDoNumero.value.id).then(facebook.recomecar);
  // O Facebook não abriu nesta página: pelo QR Code dá para conectar já.
  if (estado === 'sem-facebook' && passo.value === 'oficial') {
    voltarAoAparelho();
    recado.value = texto(
      noCelular.value ? 'OFICIAL.FORA_DO_AR_CELULAR' : 'OFICIAL.FORA_DO_AR'
    );
  }
});

const EM_USO = {
  phone_in_another_account: 'OUTRA_CONTA',
  phone_in_use_outside: 'OUTRO_SISTEMA',
};
const criar = async (numero, tentativa = 1) => {
  try {
    const { data } = await WahaInboxAPI.create({
      phone: numero,
      name: numero,
      aiAgent: true,
    });
    return data;
  } catch (erro) {
    // O serviço de conexão às vezes demora a responder: tenta mais uma vez.
    const codigo = erro.response?.data?.error;
    if (codigo !== 'engine_unavailable' || tentativa > 1) throw erro;
    return criar(numero, tentativa + 1);
  }
};
const preparar = async () => {
  if (preparando.value) return;
  preparando.value = true;
  vez += 1;
  const minha = vez;
  const numero = telefone.value;
  recusado.value = false;
  recado.value = '';
  try {
    // O servidor também diz que é novo o canal que ficou pela metade outro dia:
    // vale a lista de antes do pedido. Sem ela, o canal fica.
    const temLista = await store.dispatch('inboxes/get');
    // Ela corrigiu o número nesse meio-tempo: o errado nem chega a virar canal.
    if (minha !== vez) return;
    const deAntes = canais.value.map(({ id }) => id);
    const criado = await criar(numero);
    await store.dispatch('inboxes/get');
    if (temLista && !criado.existing && !deAntes.includes(criado.id))
      paraTras.add(criado.id);
    const novo = canais.value.find(caixa => caixa.id === criado.id) || {
      id: criado.id,
      name: criado.name,
      channel_type: INBOX_TYPES.API,
      waha_phone_number: numero,
    };
    if (minha !== vez) {
      canal.value = canal.value || novo;
      return;
    }
    canal.value = novo;
    // No computador, quem já pediu o código segue com ele no número novo. No
    // celular é sempre o código, com a fala de lá.
    const comCodigo = !noCelular.value && modo.value !== 'qr';
    modo.value = comCodigo ? 'codigo' : 'qr';
    irPara('aparelho');
  } catch (erro) {
    if (minha !== vez) return;
    const codigo = erro.response?.data?.error;
    if (EM_USO[codigo]) {
      emUso.value = EM_USO[codigo];
      irPara('em_uso');
    } else if (codigo === 'invalid_phone') {
      recusado.value = true;
    } else {
      falhas.value += 1;
      recado.value = texto('NUMERO.NAO_DEU');
    }
  } finally {
    if (minha === vez) preparando.value = false;
  }
};
// Na hora: quem diz o número falando já pede o código em seguida.
watch(
  telefone,
  () => {
    largarOPreparo();
    recusado.value = false;
  },
  { flush: 'sync' }
);

const abrirFormulario = provider => {
  guardarVoltaAoGuia(accountId.value);
  // Quem antes tinha saído de um agente para conectar agora termina aqui, e não nele (#4147).
  esquecerVolta();
  router.push(
    accountScopedRoute(
      'settings_inboxes_page_channel',
      { sub_page: 'whatsapp' },
      { provider }
    )
  );
};
// Na Twilio, o "oi" só chega com o endereço colado lá: ela volta a ele, com o canal que já preencheu.
const conferirOEndereco = () => {
  guardarVoltaAoGuia(accountId.value);
  esquecerVolta();
  router.push(
    accountScopedRoute(
      ROTAS.PRONTO,
      { inbox_id: canal.value.id },
      { nao_chegou: '1' }
    )
  );
};
const verConversas = () =>
  router.push(
    accountScopedRoute('inbox_dashboard', { inbox_id: canal.value.id })
  );

// O que a cena em pé está dizendo (as que têm vários momentos contam aqui).
const daCena = ref('');
const fala = computed(() => {
  if (recado.value) return recado.value;
  switch (passo.value) {
    case 'numero':
      return texto('NUMERO.FALA');
    case 'em_uso':
      return texto('EM_USO.FALA');
    case 'dados':
      return texto('DADOS.FALA');
    default:
      return daCena.value;
  }
});
watch(fala, agora => emit('fala', agora), { immediate: true });
watch(
  passo,
  agora => {
    if (agora === 'conectou') emit('conectou');
  },
  { immediate: true }
);

const resposta = ref(null);
// Em que tela ela está, para o Guia entender o que ela diz.
const tela = computed(() => {
  if (passo.value === 'conectou') return resposta.value?.tela || 'conectou';
  if (passo.value === 'aparelho')
    return noCelular.value && modo.value === 'qr' ? 'codigo' : modo.value;
  if (passo.value !== 'oficial') return passo.value;
  if (['janela', 'conectando', 'conferindo'].includes(facebook.estado.value))
    return 'janela';
  return facebook.estado.value === 'inicio' ? 'oficial' : 'falhou';
});

// Pediu falando ou escrevendo: a tela vai para o mesmo lugar do toque.
const levar = ({ ir, numero }) => {
  if (passo.value === 'conectou') {
    resposta.value?.levar(ir);
    return;
  }
  if (ir === 'numero') {
    trocar();
    if (numero) {
      telefone.value = numero;
      preparar();
    }
  }
  if (['qr', 'codigo', 'aviso'].includes(ir)) {
    voltarAoAparelho();
    modo.value = ir;
  }
  if (ir === 'dados') irPara('dados');
  if (['oficial', 'apagar'].includes(ir) && temOficial.value) {
    irPara('oficial');
    apagar.value = ir === 'apagar';
  }
};

// -> a chave ficou aqui?
const colar = chave => Boolean(resposta.value?.colar(chave));

defineExpose({ levar, colar, tela, temOficial, noCelular });
</script>

<template>
  <CenaNumero
    v-if="passo === 'numero'"
    v-model="telefone"
    :preparando="preparando"
    :recusado="recusado"
    :insistiu="falhas > 1"
    :pode-voltar="Boolean(doCelular)"
    :no-celular="noCelular"
    @preparar="preparar"
    @voltar="voltarAoAparelho"
    @oficial="irParaOOficial"
  />
  <CenaAparelho
    v-else-if="passo === 'aparelho'"
    :key="canal.id"
    v-model:modo="modo"
    :inbox="canal"
    :no-celular="noCelular"
    :nome="nome"
    :voltou="props.voltou && canal.id === inicio?.canal.id"
    @conectou="conectou(canal.id)"
    @trocar="trocar"
    @outro="comOutroNumero"
    @sumiu="sumiu"
    @oficial="irParaOOficial"
    @fala="daCena = $event"
  />
  <CenaEmUso
    v-else-if="passo === 'em_uso'"
    :numero="telefone"
    :onde="emUso"
    @trocar="irPara('numero')"
  />
  <CenaFacebook
    v-else-if="passo === 'oficial'"
    v-model:apagar="apagar"
    :facebook="facebook"
    :no-celular="noCelular"
    :voltar="voltar"
    :cadastro="cadastro"
    @voltar="voltarAoAparelho"
    @dados="irPara('dados')"
    @fala="daCena = $event"
  />
  <CenaDados
    v-else-if="passo === 'dados'"
    :voltar="voltar"
    @abrir="abrirFormulario"
    @voltar="voltarAoAparelho"
  />
  <PrimeiraResposta
    v-else
    ref="resposta"
    :canal="canal"
    :agente="agente"
    :empresa="empresa"
    :no-celular="noCelular"
    :voltou="inicio?.passo === 'conectou'"
    @fala="daCena = $event"
    @nao-chegou="conferirOEndereco"
    @ver-conversas="verConversas"
  />
</template>
