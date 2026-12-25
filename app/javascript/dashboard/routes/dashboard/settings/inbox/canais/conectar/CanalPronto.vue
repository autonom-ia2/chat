<script setup>
// #3651 — Pronto: o que ficou ligado (o canal, o número e quem atende) e um botão principal só, "Ver as conversas". O
// resto é opcional e fica embaixo. Quem terminou sem ler o QR Code vê outra tela: a última etapa não ganha o ✓, o título
// diz o que falta e o botão principal leva de volta ao QR Code. #3651 PR 2: no WhatsApp oficial não há QR Code. O que
// pode faltar é o cadastro do número que a Meta ainda pede: quem conectou pelo Facebook conclui aqui mesmo, entrando com o
// Facebook de novo (a mesma reautorização das configurações do canal); quem conectou com os dados da Meta não tem como
// concluir sozinho, e o botão principal é o suporte. A Twilio tem a tela própria, com o endereço para colar no painel de lá.
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import whatsappChannel from 'dashboard/api/channel/whatsappChannel';
import { useWhatsappEmbeddedSignup } from 'dashboard/composables/useWhatsappEmbeddedSignup';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { setupFacebookSdk } from '../../channels/whatsapp/utils';
import PedirAjudaAEquipe from './PedirAjudaAEquipe.vue';
import { idiomaDoPainel } from 'dashboard/components-next/conversa-canal/dataDaConversa';
import NumeroComBandeira from '../NumeroComBandeira.vue';
import { enderecoDoCanal } from '../estadoDoCanal';
import { conexaoDoCanal } from './conexaoDoCanal';
import { useCanalDaJornada } from './useCanalDaJornada';
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import { useJanelaEscondida } from './useJanelaEscondida';
import SemCanal from './SemCanal.vue';
import ProntoDaTwilio from './ProntoDaTwilio.vue';
import ProntoDoEmail from './email/ProntoDoEmail.vue';
import ProntoDoSite from './site/ProntoDoSite.vue';
import ProntoDaMeta from './meta/ProntoDaMeta.vue';
import { useVoltaAoAgente } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useVoltaAoAgente';
import { FALTA } from 'dashboard/routes/dashboard/autonomia/agentes/utils/seguroDoCliente';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { useFimDaJornada } from './fimDaJornada';
import { ROTAS, rotaDoPasso } from './jornada';
import { canalDaMeta } from './meta/metaDaJornada';

const { t, locale } = useI18n();
const route = useRoute();
const {
  accountId,
  inboxId,
  caixa,
  oficial,
  email,
  site,
  buscando,
  falhou,
  buscarCanais,
  listaDeCanais,
} = useCanalDaJornada();

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.${chave}`, valores);

const eu = useMapGetter('getCurrentUser');
const twilio = computed(
  () => oficial.value && caixa.value?.channel_type === INBOX_TYPES.TWILIO
);
// O número veio do WhatsApp Business do celular (o Facebook disse): as conversas de lá estão vindo, e o aplicativo precisa
// ser aberto de vez em quando. Só quem administra a conta recebe esse dado do canal.
const doAplicativo = computed(
  () => !!caixa.value?.provider_config?.signup_is_coexistence
);
// O oficial que entrou pelo Facebook conclui o cadastro do número aqui; o dos dados da Meta depende do suporte.
const peloFacebook = computed(
  () => caixa.value?.provider_config?.source === 'embedded_signup'
);
const conexao = computed(() => conexaoDoCanal(caixa.value));
const conectado = computed(() => conexao.value === 'conectado');

// O oficial criado com os dados da Meta pode estar conectado e ainda assim não receber: a Meta não confirmou o endereço
// das mensagens, e o canal não fica marcado por isso. O Pronto pergunta à Meta antes de dizer que já atende.
// '' (ainda não sabe, ou a conferência não respondeu: vale o canal) | 'certo' | 'falta'
const peloManual = computed(
  () => caixa.value?.provider_config?.source === 'manual_setup_v2'
);
const confereEndereco = computed(
  () => oficial.value && peloManual.value && conectado.value
);
const endereco = ref('');
const enderecoDasMensagens = ref('');
const conferindoEndereco = ref(false);
const respostaDaMeta = ref('');
const verRespostaDaMeta = ref(false);
// Depois de uma conferência que não resolveu, a tela diz que conferiu e o suporte passa a ser o principal.
const conferiu = ref(false);
const lerEndereco = data => {
  enderecoDasMensagens.value = data?.callback_url || '';
  endereco.value =
    data?.callback_configured && data?.subscription_verified
      ? 'certo'
      : 'falta';
};
watch(
  confereEndereco,
  async agora => {
    if (!agora) return;
    try {
      const { data } = await whatsappChannel.getManualWebhookStatus(
        inboxId.value
      );
      lerEndereco(data);
    } catch {
      endereco.value = '';
    }
  },
  { immediate: true }
);
const conferirDeNovo = async () => {
  if (conferindoEndereco.value) return;
  conferindoEndereco.value = true;
  respostaDaMeta.value = '';
  verRespostaDaMeta.value = false;
  try {
    const { data } = await whatsappChannel.setupManualWebhook(inboxId.value);
    lerEndereco(data);
    conferiu.value = true;
  } catch (erro) {
    // Só a resposta do servidor conta como conferência feita (e como resposta da Meta); a internet que caiu no meio não.
    respostaDaMeta.value = erro?.response
      ? parseAPIErrorResponse(erro) || ''
      : '';
    conferiu.value = !!erro?.response;
  } finally {
    conferindoEndereco.value = false;
  }
};
const naoChegam = computed(
  () => confereEndereco.value && endereco.value === 'falta'
);
// Conectado de verdade: o canal e, no dos dados da Meta, o endereço das mensagens.
const atende = computed(() => conectado.value && !naoChegam.value);
// Número bloqueado pelo WhatsApp ou conserto do nosso lado: ler o QR Code não resolve, e a tela não manda ler. O botão
// abre a conexão do canal, que explica o que fazer. O bloqueio é dito com o nome dele.
const bloqueado = computed(() => conexao.value === 'bloqueado');
const parada = computed(() => bloqueado.value || conexao.value === 'parada');
// 'FALTA' (ler o QR Code), 'BLOQUEADO' ou 'PARADA': o grupo de textos do que falta para conectar.
const oQueFalta = computed(() => {
  if (oficial.value) return 'OFICIAL.REGISTRO';
  if (bloqueado.value) return 'BLOQUEADO';
  return parada.value ? 'PARADA' : 'FALTA';
});
// O número não quebra no meio da linha, e no texto vai do mesmo jeito que no resumo: (11) 90000-0007.
const numero = computed(() => enderecoDoCanal(caixa.value));
const numeroInteiro = computed(() =>
  String(telefoneNoTexto(numero.value || '') || '')
    .replaceAll(' ', '\u00a0')
    .replaceAll('-', '\u2011')
);

// Quem atende, como se fala: "Você e Bruno Lima". Se a busca falhar, a linha some: o resto do resumo continua certo.
// Os nomes são montados na hora de mostrar: no F5 o idioma do painel chega depois desta tela.
const pessoas = ref(null);
onMounted(async () => {
  try {
    const { data } = await InboxMembersAPI.show(inboxId.value);
    pessoas.value = data.payload || [];
  } catch {
    pessoas.value = null;
  }
});
// Ninguém marcado (quem veio direto para cá, sem passar por "Quem atende"): a tela não diz que a equipe está escolhida.
const semEquipe = computed(() => pessoas.value?.length === 0);
const quemAtende = computed(() => {
  if (!pessoas.value) return '';
  if (semEquipe.value) return tk('RESUMO.NINGUEM');
  const nomes = [
    ...(pessoas.value.some(pessoa => pessoa.id === eu.value.id)
      ? [tk('RESUMO.VOCE')]
      : []),
    ...pessoas.value
      .filter(pessoa => pessoa.id !== eu.value.id)
      .map(pessoa => pessoa.name),
  ];
  return new Intl.ListFormat(idiomaDoPainel(locale.value), {
    style: 'long',
    type: 'conjunction',
  }).format(nomes);
});

const verConversas = computed(() => ({
  name: 'inbox_dashboard',
  params: { accountId: accountId.value, inbox_id: inboxId.value },
}));
// Para quem veio do Guia, o caminho é um só: voltar a ele (#4087).
const {
  comOGuia,
  destino: destinoFinal,
  rotulo: rotuloFinal,
} = useFimDaJornada({
  canal: () => caixa.value,
  conversas: () => verConversas.value,
  rotulo: () => tk('VER_CONVERSAS'),
});
// #4066: a pessoa veio do agente para conectar um canal; o botão principal leva de volta a ele, com o canal que ela acabou
// de conectar. #4147: também no Pronto do Instagram, do Messenger, do e-mail e do site.
const voltaAoAgente = useVoltaAoAgente(FALTA.CONECTAR);
const volta = computed(() => {
  if (semEquipe.value || !voltaAoAgente) return null;
  const { rotulo, rota } = voltaAoAgente;
  return {
    rotulo,
    rota: { ...rota, query: { ...rota.query, conectou: inboxId.value } },
  };
});
const configuracoes = aba => ({
  name: 'settings_inbox_show',
  params: {
    accountId: accountId.value,
    inboxId: inboxId.value,
    ...(aba ? { tab: aba } : {}),
  },
});
// O que fazer no oficial em vez de trazer conversas antigas: a mensagem pronta, que o WhatsApp exige para chamar quem
// não escreveu nas últimas 24 horas. A tela dela é só de quem administra a conta.
const papel = useMapGetter('getCurrentRole');
const admin = computed(() => papel.value === 'administrator');
const doMeio = computed(() => {
  if (!oficial.value)
    return {
      chave: 'ANTIGAS',
      icone: 'i-lucide-history',
      destino: configuracoes('connection'),
    };
  if (!admin.value) return null;
  return {
    chave: 'MODELO',
    icone: 'i-lucide-file-text',
    destino: {
      name: 'settings_templates',
      params: { accountId: accountId.value },
    },
  };
});
const proximos = computed(() =>
  [
    { chave: 'TESTE', icone: 'i-lucide-send', destino: verConversas.value },
    doMeio.value,
    {
      chave: 'AJUSTAR',
      icone: 'i-lucide-sliders-horizontal',
      destino: configuracoes(),
    },
  ].filter(Boolean)
);
// Onde resolver o que falta no celular: a tela do QR Code.
const ondeResolver = computed(() => rotaDoPasso(route, ROTAS.CONECTAR));

// O cadastro do número que o Facebook ainda pede, concluído aqui: entra com o Facebook de novo e a tela segue sozinha.
// 'parado' | 'janela' | 'concluindo' | 'fechou' | 'falhou' | 'sem-facebook' (a janela do Facebook não carregou)
// | 'lista' (o cadastro foi concluído, mas a lista de canais não veio)
// | 'ainda-pede' (o Facebook aceitou e o canal continua pedindo: entrar de novo não resolve, o suporte resolve)
const store = useStore();
const { runEmbeddedSignup, reopenEmbeddedSignup } = useWhatsappEmbeddedSignup();
const concluiAqui = computed(
  () => oficial.value && !conectado.value && peloFacebook.value
);
const cadastro = ref('parado');
const respostaDoCadastro = ref('');
const verResposta = ref(false);
const concluindo = computed(() =>
  ['janela', 'concluindo'].includes(cadastro.value)
);
// O Facebook já na página antes do toque: o navegador abre a janela sem tratar como propaganda.
watch(
  concluiAqui,
  agora => {
    if (agora)
      setupFacebookSdk(
        window.chatwootConfig?.whatsappAppId,
        window.chatwootConfig?.whatsappApiVersion
      ).catch(() => {});
  },
  { immediate: true }
);
// A lista que não veio não desfaz o cadastro: a tela tenta de novo sozinha e, se não vier, oferece atualizar, sem pedir
// o Facebook outra vez.
const NOVAS_TENTATIVAS = 3;
const ENTRE_TENTATIVAS = 2000;
const esperar = ms =>
  new Promise(resolve => {
    setTimeout(resolve, ms);
  });
// Quem saiu da tela no meio das tentativas não continua buscando a lista (nem a da conta para onde foi).
let saiu = false;
onUnmounted(() => {
  saiu = true;
});
// O toque em "Atualizar a tela" não volta para 'concluindo': o cadastro está salvo, e a tela não pode dizer que falta
// concluí-lo. Ela continua em 'lista', com o botão carregando. Se a lista não vier de novo, o suporte passa a ser o
// principal, como no "Conferir de novo" dos dados da Meta.
const atualizandoLista = ref(false);
const atualizouSemLista = ref(false);
const atualizarLista = async ({ manual = false } = {}) => {
  if (manual) atualizandoLista.value = true;
  else cadastro.value = 'concluindo';
  for (let tentativa = 0; tentativa <= NOVAS_TENTATIVAS; tentativa += 1) {
    // eslint-disable-next-line no-await-in-loop
    if (tentativa) await esperar(ENTRE_TENTATIVAS);
    if (saiu) return;
    // eslint-disable-next-line no-await-in-loop
    if (await store.dispatch('inboxes/get')) {
      atualizandoLista.value = false;
      cadastro.value = concluiAqui.value ? 'ainda-pede' : 'parado';
      return;
    }
  }
  atualizandoLista.value = false;
  atualizouSemLista.value = manual;
  cadastro.value = 'lista';
};
const concluirCadastro = async () => {
  if (concluindo.value) return;
  respostaDoCadastro.value = '';
  verResposta.value = false;
  // A janela que não carrega (internet, bloqueador) não é o Facebook recusando: o caminho é outro.
  try {
    await setupFacebookSdk(
      window.chatwootConfig?.whatsappAppId,
      window.chatwootConfig?.whatsappApiVersion
    );
  } catch {
    cadastro.value = 'sem-facebook';
    return;
  }
  cadastro.value = 'janela';
  let credenciais;
  try {
    credenciais = await runEmbeddedSignup();
  } catch (erro) {
    respostaDoCadastro.value = erro?.message || '';
    cadastro.value = 'falhou';
    return;
  }
  if (!credenciais) {
    cadastro.value = 'fechou';
    return;
  }
  cadastro.value = 'concluindo';
  try {
    const { data } = await whatsappChannel.reauthorizeWhatsApp({
      inboxId: inboxId.value,
      ...credenciais,
    });
    if (!data?.success) throw new Error(data?.message || '');
  } catch (erro) {
    respostaDoCadastro.value =
      (erro?.response ? parseAPIErrorResponse(erro) : erro?.message) || '';
    cadastro.value = 'falhou';
    return;
  }
  // Concluído no Facebook. Com a lista em dia, o canal deixa de pedir o cadastro e a tela vira o Pronto.
  await atualizarLista();
};
const { naoVeAJanela, abrirAJanelaDeNovo } = useJanelaEscondida(
  computed(() => cadastro.value === 'janela'),
  reopenEmbeddedSignup
);
// O aviso do que falta no oficial muda com o cadastro em andamento.
const CADASTRO = {
  janela: { titulo: 'JANELA_TITULO', texto: 'JANELA_TEXTO', espera: true },
  concluindo: {
    titulo: 'CONCLUINDO_TITULO',
    texto: 'CONCLUINDO_TEXTO',
    espera: true,
  },
  fechou: { titulo: 'FECHOU_TITULO', texto: 'FECHOU_TEXTO' },
  falhou: { titulo: 'FALHOU_TITULO', texto: 'FALHOU_TEXTO' },
  'sem-facebook': {
    titulo: 'SEM_FACEBOOK_TITULO',
    texto: 'SEM_FACEBOOK_TEXTO',
  },
  lista: {
    titulo: 'LISTA_TITULO',
    texto: 'LISTA_TEXTO',
    tom: 'azul',
    icone: 'i-lucide-refresh-cw',
  },
  'ainda-pede': { titulo: 'AINDA_PEDE_TITULO', texto: 'AINDA_PEDE_TEXTO' },
};
const avisoDoCadastro = computed(() => {
  if (!oficial.value) return null;
  if (!peloFacebook.value)
    return { titulo: 'AVISO_TITULO', texto: 'SUPORTE_TEXTO' };
  if (cadastro.value === 'lista' && atualizandoLista.value)
    return {
      titulo: 'LISTA_ATUALIZANDO_TITULO',
      texto: 'LISTA_ATUALIZANDO_TEXTO',
      espera: true,
    };
  if (cadastro.value === 'lista' && atualizouSemLista.value)
    return { ...CADASTRO.lista, texto: 'LISTA_TEXTO_DE_NOVO' };
  return (
    CADASTRO[cadastro.value] || { titulo: 'AVISO_TITULO', texto: 'AVISO_TEXTO' }
  );
});
const tomDoCadastro = computed(() => {
  const aviso = avisoDoCadastro.value;
  if (aviso?.tom) return aviso.tom;
  return aviso?.espera ? 'azul' : 'ambar';
});

// O oficial que não veio pelo Facebook não tem cadastro a concluir aqui: quem libera é a Meta, com o suporte. Nem o que
// veio, quando o Facebook aceitou e o canal continua pedindo.
const doSuporte = computed(
  () =>
    oficial.value && (!peloFacebook.value || cadastro.value === 'ainda-pede')
);
// O título e o subtítulo dizem o mesmo que o aviso e o trilho: o que falta, uma coisa ou as duas.
const titulo = computed(() => {
  if (naoChegam.value) return tk('OFICIAL.ENDERECO.TITULO');
  if (!conectado.value) {
    if (oficial.value && cadastro.value === 'lista')
      return tk('OFICIAL.REGISTRO.LISTA_TITULO_TELA');
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return tk(`${oQueFalta.value}.TITULO${doSuporte.value ? '_SUPORTE' : ''}`);
  }
  return semEquipe.value ? tk('SEM_EQUIPE.TITULO') : tk('TITULO');
});
const apoio = computed(() => {
  const dois = semEquipe.value ? '_DOIS' : '';
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  if (naoChegam.value) return tk(`OFICIAL.ENDERECO.APOIO${dois}`);
  if (!conectado.value) {
    if (oficial.value && cadastro.value === 'lista')
      return tk('OFICIAL.REGISTRO.LISTA_APOIO');
    const sufixo = doSuporte.value ? '_SUPORTE' : '';
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return tk(`${oQueFalta.value}.APOIO${sufixo}${dois}`);
  }
  return semEquipe.value ? tk('SEM_EQUIPE.APOIO') : tk('APOIO');
});
// O cadastro concluído com a lista que não veio não é conexão que falhou: o trilho não acusa o passo.
const pendentes = computed(() => [
  ...(atende.value || cadastro.value === 'lista' ? [] : [1]),
  ...(semEquipe.value ? [2] : []),
]);
</script>

<template>
  <SemCanal
    v-if="!caixa"
    :passo="3"
    :titulo="tk('TITULO')"
    :buscando="buscando"
    :falhou="falhou"
    :lista-de-canais="listaDeCanais"
    @tentar="buscarCanais"
  />
  <ProntoDaTwilio
    v-else-if="twilio"
    :caixa="caixa"
    :numero="numero"
    :quem-atende="quemAtende"
    :sem-equipe="semEquipe"
  />
  <!-- #3793 PR 5: o e-mail tem o Pronto dele (sem QR Code, número nem cadastro da Meta). -->
  <ProntoDoEmail
    v-else-if="email"
    :caixa="caixa"
    :quem-atende="quemAtende"
    :sem-equipe="semEquipe"
    :volta="volta"
  />
  <!-- #3910: o chat do site tem o Pronto dele (no site, código mandado ou ainda por mandar). -->
  <ProntoDoSite
    v-else-if="site"
    :caixa="caixa"
    :quem-atende="quemAtende"
    :sem-equipe="semEquipe"
    :volta="volta"
  />
  <!-- #3911: o Instagram e o Messenger do Facebook têm o Pronto deles (o perfil ou a Página, e o teste do "oi"). -->
  <ProntoDaMeta
    v-else-if="canalDaMeta(caixa)"
    :caixa="caixa"
    :quem-atende="quemAtende"
    :sem-equipe="semEquipe"
    :volta="volta"
  />
  <MolduraDaJornada
    v-else
    :passo="atende && !semEquipe ? 4 : 3"
    :titulo="titulo"
    :oficial="oficial"
    :pendentes="pendentes"
  >
    <template #apoio>
      <p>{{ apoio }}</p>
    </template>

    <section
      data-canal-pronto
      :data-conectado="atende"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        v-if="!conectado && avisoDoCadastro"
        data-falta-o-cadastro
        :data-cadastro="cadastro"
        :alerta="tomDoCadastro === 'ambar'"
        :tom="tomDoCadastro"
        :girando="avisoDoCadastro.espera"
        :icone="
          avisoDoCadastro.espera
            ? ''
            : avisoDoCadastro.icone || 'i-lucide-unplug'
        "
        :titulo="tk(`OFICIAL.REGISTRO.${avisoDoCadastro.titulo}`)"
        :texto="tk(`OFICIAL.REGISTRO.${avisoDoCadastro.texto}`)"
      >
        <template v-if="cadastro === 'janela' && naoVeAJanela" #rodape>
          <div data-nao-ve-a-janela class="flex flex-col gap-3">
            <p class="m-0 text-base leading-relaxed text-n-slate-12">
              {{ t('CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.JANELA.NAO_VE') }}
            </p>
            <div class="flex flex-col sm:flex-row">
              <BotaoDaJornada
                data-abrir-de-novo
                secundario
                icone="i-ri-facebook-circle-fill"
                :rotulo="
                  t('CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.FECHOU.BOTAO')
                "
                @click="abrirAJanelaDeNovo"
              />
            </div>
          </div>
        </template>
        <template
          v-else-if="cadastro === 'falhou' && respostaDoCadastro"
          #rodape
        >
          <button
            type="button"
            data-ver-resposta
            :aria-expanded="verResposta"
            class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="verResposta = !verResposta"
          >
            {{ tk('OFICIAL.REGISTRO.VER_RESPOSTA') }}
            <span
              class="size-4"
              :class="
                verResposta ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
              "
              aria-hidden="true"
            />
          </button>
          <p
            v-if="verResposta"
            data-resposta
            class="p-3 m-0 text-sm break-words rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak"
          >
            {{ respostaDoCadastro }}
          </p>
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="!conectado"
        :data-falta-o-qr="!parada || undefined"
        :data-conexao-parada="parada || undefined"
        alerta
        :tom="bloqueado ? 'rubi' : 'ambar'"
        :icone="
          {
            FALTA: 'i-lucide-qr-code',
            PARADA: 'i-lucide-unplug',
          }[oQueFalta] || ''
        "
        :titulo="tk(`${oQueFalta}.AVISO_TITULO`)"
        :texto="tk(`${oQueFalta}.AVISO_TEXTO`)"
      />
      <AvisoDaJornada
        v-else-if="naoChegam"
        data-nao-chegam
        :alerta="!conferindoEndereco"
        :tom="conferindoEndereco ? 'azul' : 'ambar'"
        :girando="conferindoEndereco"
        :icone="conferindoEndereco ? '' : 'i-lucide-inbox'"
        :titulo="
          tk(
            `OFICIAL.ENDERECO.${conferindoEndereco ? 'CONFERINDO_TITULO' : 'AVISO_TITULO'}`
          )
        "
        :texto="
          tk(
            `OFICIAL.ENDERECO.${conferindoEndereco ? 'CONFERINDO_TEXTO' : conferiu ? 'AVISO_TEXTO_DE_NOVO' : 'AVISO_TEXTO'}`
          )
        "
      >
        <template v-if="respostaDaMeta && !conferindoEndereco" #rodape>
          <button
            type="button"
            data-ver-resposta-da-meta
            :aria-expanded="verRespostaDaMeta"
            class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="verRespostaDaMeta = !verRespostaDaMeta"
          >
            {{ tk('OFICIAL.ENDERECO.VER_RESPOSTA') }}
            <span
              class="size-4"
              :class="
                verRespostaDaMeta
                  ? 'i-lucide-chevron-up'
                  : 'i-lucide-chevron-down'
              "
              aria-hidden="true"
            />
          </button>
          <p
            v-if="verRespostaDaMeta"
            data-resposta-da-meta
            class="p-3 m-0 text-sm break-words rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak"
          >
            {{ respostaDaMeta }}
          </p>
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="semEquipe"
        data-sem-equipe
        alerta
        icone="i-lucide-users"
        :titulo="tk('SEM_EQUIPE.AVISO_TITULO')"
        :texto="tk('SEM_EQUIPE.AVISO_TEXTO')"
      />
      <AvisoDaJornada
        v-if="conectado && doAplicativo"
        data-do-aplicativo
        tom="azul"
        icone="i-lucide-smartphone"
        :titulo="tk('OFICIAL.DO_APLICATIVO.TITULO')"
        :texto="tk('OFICIAL.DO_APLICATIVO.TEXTO')"
      />

      <dl
        data-resumo
        class="grid grid-cols-1 gap-3 p-0 m-0"
        :class="quemAtende ? 'sm:grid-cols-3' : 'sm:grid-cols-2'"
      >
        <div class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1">
          <dt class="text-sm text-n-slate-11">{{ tk('RESUMO.CANAL') }}</dt>
          <dd class="m-0 text-lg font-semibold break-words text-n-slate-12">
            {{ caixa.name }}
          </dd>
        </div>
        <div class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1">
          <dt class="text-sm text-n-slate-11">{{ tk('RESUMO.NUMERO') }}</dt>
          <dd class="m-0 text-lg font-semibold text-n-slate-12">
            <NumeroComBandeira :texto="numero" />
          </dd>
        </div>
        <div
          v-if="quemAtende"
          class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1"
          data-quem
        >
          <dt class="text-sm text-n-slate-11">{{ tk('RESUMO.QUEM') }}</dt>
          <dd class="m-0 text-lg font-semibold break-words text-n-slate-12">
            {{ quemAtende }}
          </dd>
        </div>
      </dl>

      <div class="flex flex-col gap-3 sm:flex-row">
        <template v-if="naoChegam">
          <PedirAjudaAEquipe
            v-if="conferiu"
            motivo="META_ENDERECO"
            :caixa="caixa"
            :endereco-das-mensagens="enderecoDasMensagens"
            principal
          />
          <BotaoDaJornada
            data-conferir-de-novo
            icone="i-lucide-refresh-cw"
            :secundario="conferiu"
            :carregando="conferindoEndereco"
            :rotulo="tk('OFICIAL.ENDERECO.CONFERIR')"
            @click="conferirDeNovo"
          />
          <PedirAjudaAEquipe
            v-if="!conferiu"
            motivo="META_ENDERECO"
            :caixa="caixa"
            :endereco-das-mensagens="enderecoDasMensagens"
          />
          <BotaoDaJornada
            v-if="semEquipe"
            data-escolher-quem-atende
            secundario
            icone="i-lucide-users"
            :para="rotaDoPasso(route, ROTAS.QUEM)"
            :rotulo="tk('SEM_EQUIPE.ESCOLHER')"
          />
        </template>
        <template v-else-if="conectado">
          <BotaoDaJornada
            v-if="semEquipe"
            data-escolher-quem-atende
            icone="i-lucide-users"
            :para="rotaDoPasso(route, ROTAS.QUEM)"
            :rotulo="tk('SEM_EQUIPE.ESCOLHER')"
          />
          <BotaoDaJornada
            v-if="volta"
            data-voltar-ao-agente
            seta
            :para="volta.rota"
            :rotulo="volta.rotulo"
          />
          <BotaoDaJornada
            data-ver-conversas
            :secundario="semEquipe || Boolean(volta)"
            :seta="!semEquipe && !volta"
            :para="destinoFinal"
            :rotulo="rotuloFinal"
          />
          <BotaoDaJornada
            v-if="!semEquipe && !volta && !comOGuia"
            data-outro-canal
            secundario
            icone="i-lucide-plus"
            :para="{ name: 'settings_inbox_new', params: { accountId } }"
            :rotulo="tk('OUTRO_CANAL')"
          />
        </template>
        <template v-else-if="oficial">
          <template v-if="peloFacebook && cadastro !== 'ainda-pede'">
            <PedirAjudaAEquipe
              v-if="cadastro === 'lista' && atualizouSemLista"
              motivo="LISTA_NAO_VEIO"
              :caixa="caixa"
              principal
            />
            <BotaoDaJornada
              v-if="cadastro === 'lista'"
              data-atualizar-a-tela
              icone="i-lucide-refresh-cw"
              :secundario="atualizouSemLista"
              :carregando="atualizandoLista"
              :rotulo="tk('OFICIAL.REGISTRO.ATUALIZAR')"
              @click="atualizarLista({ manual: true })"
            />
            <BotaoDaJornada
              v-else-if="!concluindo"
              data-concluir-cadastro
              icone="i-ri-facebook-circle-fill"
              :rotulo="tk('OFICIAL.REGISTRO.VER')"
              @click="concluirCadastro"
            />
            <PedirAjudaAEquipe
              v-if="['falhou', 'sem-facebook'].includes(cadastro)"
              motivo="CADASTRO_DO_NUMERO"
              :caixa="caixa"
            />
          </template>
          <PedirAjudaAEquipe
            v-else
            :motivo="peloFacebook ? 'CADASTRO_NAO_FIRMOU' : 'META_LIBERAR'"
            :caixa="caixa"
            principal
          />
          <BotaoDaJornada
            v-if="semEquipe && !concluindo"
            data-escolher-quem-atende
            secundario
            icone="i-lucide-users"
            :para="rotaDoPasso(route, ROTAS.QUEM)"
            :rotulo="tk('SEM_EQUIPE.ESCOLHER')"
          />
          <BotaoDaJornada
            v-else-if="!concluindo"
            data-ir-para-canais
            secundario
            :para="listaDeCanais"
            :rotulo="tk('FALTA.IR_CANAIS')"
          />
        </template>
        <template v-else>
          <BotaoDaJornada
            data-ler-agora
            :icone="parada ? '' : 'i-lucide-qr-code'"
            :seta="parada"
            :para="ondeResolver"
            :rotulo="parada ? tk(`${oQueFalta}.VER`) : tk('FALTA.LER_AGORA')"
          />
          <BotaoDaJornada
            v-if="semEquipe"
            data-escolher-quem-atende
            secundario
            icone="i-lucide-users"
            :para="rotaDoPasso(route, ROTAS.QUEM)"
            :rotulo="tk('SEM_EQUIPE.ESCOLHER')"
          />
          <BotaoDaJornada
            v-else
            data-ir-para-canais
            secundario
            :para="listaDeCanais"
            :rotulo="tk('FALTA.IR_CANAIS')"
          />
        </template>
      </div>
    </section>

    <section
      v-if="atende && !comOGuia"
      data-proximos
      aria-labelledby="canal-pronto-proximos"
      class="flex flex-col gap-4"
    >
      <h2
        id="canal-pronto-proximos"
        class="m-0 text-xl font-semibold tracking-tight text-n-slate-12"
      >
        {{ tk('SE_QUISER') }}
      </h2>
      <ul
        class="grid grid-cols-1 gap-3 p-0 m-0 list-none"
        :class="proximos.length > 2 ? 'md:grid-cols-3' : 'md:grid-cols-2'"
      >
        <li v-for="item in proximos" :key="item.chave">
          <router-link
            :to="item.destino"
            :data-proximo="item.chave"
            class="flex items-start h-full gap-3 p-4 transition shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak hover:ring-n-slate-7 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          >
            <span
              class="grid shrink-0 place-items-center rounded-xl size-10 bg-n-alpha-2 text-n-slate-11"
              aria-hidden="true"
            >
              <span class="size-5" :class="item.icone" />
            </span>
            <span class="flex flex-col flex-1 min-w-0 gap-0.5">
              <span class="text-base font-semibold text-n-slate-12">
                {{ tk(`PROXIMOS.${item.chave}.TITULO`) }}
              </span>
              <span class="text-sm leading-relaxed text-n-slate-11">
                {{
                  tk(`PROXIMOS.${item.chave}.TEXTO`, { numero: numeroInteiro })
                }}
              </span>
            </span>
            <span
              class="i-lucide-arrow-right size-5 shrink-0 mt-0.5 text-n-slate-10 rtl:rotate-180"
              aria-hidden="true"
            />
          </router-link>
        </li>
      </ul>
    </section>
  </MolduraDaJornada>
</template>
