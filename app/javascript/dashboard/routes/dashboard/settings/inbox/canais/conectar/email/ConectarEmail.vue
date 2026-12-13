<script setup>
// #3793 PR 5 — conectar o e-mail, na jornada dos canais (Conectar › Quem atende › Pronto). A pessoa diz o e-mail; a
// plataforma descobre onde ele fica e mostra só o que falta: no Google e na Microsoft, entrar (e, na primeira vez, o
// guia da chave da empresa, passo a passo ou com a IA do navegador); nos outros, a senha. Cada passo fica no endereço
// (?passo=), para o "voltar" do navegador funcionar; o e-mail fica na aba, nunca no endereço. A volta do login com erro
// chega aqui pelo Adicionar canal, com o código, e cada código tem a tela que explica e leva ao conserto. A chave da
// conta só conta como pronta depois que um e-mail entrou com ela; antes disso, a tela pede uma conferida (gc, mc).
import { computed, onMounted, provide, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useBranding } from 'shared/composables/useBranding';
import EmailOauthAppAPI from 'dashboard/api/channel/emailOauthApp';
import EmailDescobertaAPI from 'dashboard/api/channel/emailDescoberta';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import PerguntaDoEmail from './PerguntaDoEmail.vue';
import ResultadoDoEmail from './ResultadoDoEmail.vue';
import OndeFica from './OndeFica.vue';
import GuiaDoGoogle from './GuiaDoGoogle.vue';
import GuiaDaMicrosoft from './GuiaDaMicrosoft.vue';
import ComAIa from './ComAIa.vue';
import ErroDoLogin from './ErroDoLogin.vue';
import { CONTEXTO_DO_EMAIL } from './contexto';
import { useEntrarComProvedor } from './useEntrarComProvedor';
import {
  descobertaPelaEscolha,
  ehGmailPessoal,
  emailGuardado,
  esquecerLogin,
  guardarEmail,
  loginGuardado,
  nomeDoApp,
  resultadoDaDescoberta,
  telaDoErro,
} from './emailDaJornada';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { installationName } = useBranding();

const guardado = emailGuardado(route.params.accountId);
const email = ref(guardado?.email || '');
const descoberta = ref(guardado?.descoberta || null);
// O provedor do login que voltou, quando a descoberta não está nesta aba (outro computador, aba nova).
const provedorDoLogin = ref('');

const passo = computed(() => String(route.query.passo || ''));
const resultado = computed(() => resultadoDaDescoberta(descoberta.value));
const provedor = computed(() =>
  ['google', 'microsoft'].includes(resultado.value)
    ? resultado.value
    : provedorDoLogin.value
);
const gmailPessoal = computed(() => ehGmailPessoal(descoberta.value));

const ir = (proximo, extra = {}) =>
  router.push({
    name: route.name,
    params: route.params,
    query: { ...(proximo ? { passo: proximo } : {}), ...extra },
  });

const guardar = () =>
  guardarEmail({
    email: email.value,
    descoberta: descoberta.value,
    conta: route.params.accountId,
  });

// A pergunta: onde fica o e-mail. Só vale a resposta da última pergunta (a pessoa pode trocar o e-mail no meio).
const buscando = ref(false);
let pedido = 0;
const descobrir = async endereco => {
  pedido += 1;
  const meu = pedido;
  email.value = endereco;
  descoberta.value = null;
  buscando.value = true;
  let achado;
  try {
    ({ data: achado } = await EmailDescobertaAPI.descobrir(endereco));
  } catch {
    achado = { situacao: 'indisponivel' };
  }
  if (meu !== pedido) return;
  descoberta.value = achado;
  buscando.value = false;
  guardar();
};
const mudou = endereco => {
  if (endereco.trim() === email.value) return;
  pedido += 1;
  buscando.value = false;
  descoberta.value = null;
};
const escolheuOnde = escolha => {
  descoberta.value = descobertaPelaEscolha(escolha, email.value);
  guardar();
  router.replace({ name: route.name, params: route.params, query: {} });
};

// A chave da conta no Google ou na Microsoft: já existe? Quem não mexe nas integrações não lê (403).
const chave = ref({ estado: 'parada' });
const callbackPadrao = qual => `${window.location.origin}/${qual}/callback`;
// A resposta que chega depois de o provedor mudar não vale; a busca que ela deixou "buscando" volta a parada, para a
// próxima vez que o provedor aparecer buscar de novo.
const descartar = qual => {
  if (provedor.value === qual) return false;
  if (chave.value.provedor === qual) chave.value = { estado: 'parada' };
  return true;
};
const buscarChave = async qual => {
  chave.value = { estado: 'buscando', provedor: qual };
  try {
    const { data } = await EmailOauthAppAPI.get(qual);
    if (descartar(qual)) return;
    chave.value = {
      estado: 'pronta',
      provedor: qual,
      configurada: !!data.configured,
      daConta: data.source === 'account',
      caixas: Number(data.caixas_com_a_chave) || 0,
      nomes: data.nomes_das_caixas || [],
      salvaEm: data.chave_salva_em || '',
      callback: data.callback_url || callbackPadrao(qual),
      clientId: data.client_id || '',
      tenantId: data.tenant_id || '',
    };
  } catch (error) {
    if (descartar(qual)) return;
    chave.value = {
      estado: error?.response?.status === 403 ? 'sem_permissao' : 'falhou',
      provedor: qual,
      callback: callbackPadrao(qual),
    };
    if (chave.value.estado === 'sem_permissao') store.dispatch('agents/get');
  }
};
watch(
  provedor,
  qual => {
    if (
      qual &&
      (chave.value.provedor !== qual || chave.value.estado === 'parada')
    )
      buscarChave(qual);
  },
  { immediate: true }
);
const { entrando, problema, entrar, linkDaAprovacao } = useEntrarComProvedor({
  aoVoltar: () => ir('voltou'),
});

// Com a chave salva, o "sem chave" de uma tentativa anterior de entrar deixa de valer. A chave que a pessoa acabou de
// criar pelo guia não pede conferida (nova); se ela trocou a chave, nenhuma caixa entrou com a nova ainda.
const salvouAChave = dados => {
  const mesma = dados.clientId === chave.value.clientId;
  chave.value = {
    ...chave.value,
    ...dados,
    configurada: true,
    daConta: true,
    nova: true,
    caixas: mesma ? chave.value.caixas : 0,
    nomes: mesma ? chave.value.nomes : [],
  };
  problema.value = '';
};

// O nome de quem administra, quando é uma pessoa só; senão, "quem administra a conta".
const agentes = useMapGetter('agents/getAgents');
const quemAdministra = computed(() => {
  const admins = (agentes.value || []).filter(
    agente => agente.role === 'administrator'
  );
  const nome =
    admins.length === 1 && (admins[0].available_name || admins[0].name);
  return nome || t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.QUEM');
});

const marca = computed(() => installationName.value || '');
const app = computed(() => nomeDoApp(marca.value));

// "Usar outro e-mail": a pergunta volta vazia.
const outroEmail = () => {
  pedido += 1;
  buscando.value = false;
  email.value = '';
  descoberta.value = null;
  guardar();
  ir('');
};

provide(CONTEXTO_DO_EMAIL, {
  outroEmail,
  email,
  descoberta,
  provedor,
  gmailPessoal,
  chave,
  quemAdministra,
  marca,
  app,
  ir,
  entrar,
  entrando,
  problema,
  linkDaAprovacao,
  salvouAChave,
  buscarChave,
});

// A volta do login: com erro, a tela que explica; com o aviso da aprovação da Microsoft, o passo de entrar; sem nada
// (a pessoa voltou pelo navegador, ou recarregou), "você voltou sem terminar".
onMounted(() => {
  const { oauth_error: erro, oauth_aviso: aviso } = route.query;
  const login = loginGuardado();
  esquecerLogin();
  if (login?.email && login.email !== email.value) {
    email.value = login.email;
    descoberta.value = null;
  }
  if (login?.provedor) provedorDoLogin.value = login.provedor;
  const trocar = query =>
    router.replace({ name: route.name, params: route.params, query });
  if (aviso === 'admin_consent') {
    provedorDoLogin.value = 'microsoft';
    trocar({ passo: 'aprovado' });
    return;
  }
  if (erro) {
    let tela = telaDoErro(String(erro), provedor.value);
    if (login?.aprovacao && tela === 'cancelado') tela = 'recusou_aprovacao';
    if (tela === 'aprovar') tela = 'm4';
    const doGuia =
      tela.startsWith('ge') || tela.startsWith('me') || tela === 'm4';
    const caixa = route.query.caixa ? { caixa: String(route.query.caixa) } : {};
    trocar(
      doGuia
        ? { passo: tela, erro: String(erro) }
        : { passo: 'erro', motivo: tela, erro: String(erro), ...caixa }
    );
    return;
  }
  if (login) trocar({ passo: 'voltou' });
});

// A tela de cada passo. Sem o e-mail (outra aba, outro computador), volta para a pergunta.
const tela = computed(() => {
  const atual = passo.value;
  if (atual === 'aprovado') return 'microsoft';
  if (!atual || !email.value) return 'pergunta';
  if (atual === 'onde') return 'onde';
  if (atual === 'erro' || atual === 'voltou') return 'erro';
  if (atual.startsWith('g')) return 'google';
  if (atual.startsWith('m')) return 'microsoft';
  if (atual.startsWith('x')) return 'ia';
  return 'pergunta';
});
const TITULOS = {
  google: 'CONECTAR_EMAIL.G0.TITULO_TELA',
  microsoft: 'CONECTAR_EMAIL.M0.TITULO_TELA',
  ia: 'CONECTAR_EMAIL.IA.TITULO',
};
// O título acompanha onde a pessoa está: com a chave salva, o que falta é entrar; na volta sem conexão, o que houve.
const DO_PASSO = {
  g6: 'G6',
  m4: 'M4',
  gc: 'CONFERIR',
  mc: 'CONFERIR',
  ge8: 'AJUSTE_GOOGLE',
  aprovado: 'APROVADO',
  ge2: 'AJUSTE_GOOGLE',
  ge7: 'AJUSTE_GOOGLE',
  me3: 'AJUSTE_MICROSOFT',
  erro: 'ERRO',
  voltou: 'ERRO',
};
// Na volta com o e-mail que já é canal (desta conta ou de outra), "não conectou" contradiria o aviso.
const DO_MOTIVO = { so_admin: 'SO_ADMIN', em_outra_conta: 'EM_OUTRA_CONTA' };
const titulo = computed(() => {
  const doMotivo = passo.value === 'erro' && DO_MOTIVO[route.query.motivo];
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  if (doMotivo) return t(`CONECTAR_EMAIL.TITULO_DO_PASSO.${doMotivo}`);
  const doPasso = DO_PASSO[passo.value];
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  if (doPasso) return t(`CONECTAR_EMAIL.TITULO_DO_PASSO.${doPasso}`);
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(TITULOS[tela.value] || 'CONECTAR_EMAIL.TITULO');
});
</script>

<template>
  <MolduraDaJornada :passo="1" email volta-para-a-escolha :titulo="titulo">
    <template v-if="tela === 'pergunta'" #apoio>
      <p>{{ $t('CONECTAR_EMAIL.APOIO') }}</p>
    </template>

    <PerguntaDoEmail
      v-if="tela === 'pergunta'"
      :email="email"
      :buscando="buscando"
      :com-resultado="!!descoberta"
      @perguntar="descobrir"
      @mudou="mudou"
    >
      <ResultadoDoEmail v-if="descoberta && !buscando" @descobrir="descobrir" />
    </PerguntaDoEmail>
    <OndeFica v-else-if="tela === 'onde'" @escolheu="escolheuOnde" />
    <GuiaDoGoogle v-else-if="tela === 'google'" :passo="passo" />
    <GuiaDaMicrosoft v-else-if="tela === 'microsoft'" :passo="passo" />
    <ComAIa v-else-if="tela === 'ia'" :passo="passo" />
    <ErroDoLogin
      v-else
      :voltou="passo === 'voltou'"
      :motivo="String($route.query.motivo || 'falhou')"
      :erro="String($route.query.erro || '')"
    />
  </MolduraDaJornada>
</template>
