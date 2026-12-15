<script setup>
// #3911 — Conectar o Messenger da Página do Facebook: entra com o Facebook (a janela de sempre, `useFacebookPageConnect`),
// escolhe a Página e o canal nasce com o nome dela. Cada caminho que não conecta fica na tela, com a saída: a janela fechou
// (ou o navegador bloqueou), o Facebook não carregou, faltou liberar as mensagens, nenhuma Página veio, a lista não veio, a
// conexão não terminou, limite do plano e conectar pausado. O pedido que fica sem resposta pode ter criado o canal: a tela
// confere a lista antes de dizer que não deu, e segue sozinha se ele estiver lá.
import {
  computed,
  nextTick,
  onActivated,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n, I18nT } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import {
  useFacebookPageConnect,
  FACEBOOK_NOT_CONFIGURED,
} from 'dashboard/composables/useFacebookPageConnect';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';
import { useJanelaEscondida } from '../useJanelaEscondida';
import { ROTAS, ehFacebook, rotaDoPasso } from '../jornada';
import EscolherPagina from './EscolherPagina.vue';
import MostrarMais from './MostrarMais.vue';
import { tirarDoEndereco } from './metaDaJornada';
import { useNaTela } from './useNaTela';

const props = defineProps({
  // A conta não tem o Facebook liberado, ou a instalação pausou canais novos da Meta: o botão não aparece.
  foraDoAr: { type: Boolean, default: false },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const tf = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CONECTAR_META.FACEBOOK.${chave}`, valores);
const AJUDA = 'CONECTAR_META.FACEBOOK.AJUDA';
const naTela = useNaTela();

// 'inicio' | 'desfez' (veio de "Não é esta Página?") | 'abrindo' | 'janela' | 'fechou' | 'nao-carregou' | 'faltou' |
// 'buscando' | 'nao-buscou' | 'nenhuma' | 'escolher' | 'conectando' | 'nao-terminou' | 'falta-abrir' | 'limite' | 'fora'
const estado = ref('inicio');
const paginas = ref([]);
const escolhida = ref(null);
const acabouDeEntrar = ref('');
// Quantas vezes cada Página não conectou: na primeira, tentar de novo; na segunda, entrar outra vez no Facebook; da
// terceira em diante, o suporte.
const falhas = ref({});
// A entrada já feita vale para buscar as Páginas outra vez, sem passar pelo Facebook. Se falhar de novo, entra outra vez.
const buscasSemResposta = ref(0);
let chaveDaEntrada = '';
let chaveDoUsuario = '';

const papel = useMapGetter('getCurrentRole');
const admin = computed(() => papel.value === 'administrator');
const listaDeCanais = computed(() => ({
  name: 'settings_inbox_list',
  params: { accountId: route.params.accountId },
}));
const plano = computed(() => ({
  name: 'billing_settings_index',
  params: { accountId: route.params.accountId },
}));

const getInboxes = useMapGetter('inboxes/getInboxes');
const caixaDaPagina = pagina =>
  (getInboxes.value || []).find(
    caixa => ehFacebook(caixa) && String(caixa.page_id) === String(pagina.id)
  );
const paginasNaTela = computed(() =>
  paginas.value.map(pagina => {
    const caixa = caixaDaPagina(pagina);
    return {
      ...pagina,
      jaCanal: !!pagina.exists,
      canal:
        pagina.exists && caixa
          ? {
              name: 'settings_inbox_show',
              params: { accountId: route.params.accountId, inboxId: caixa.id },
            }
          : null,
    };
  })
);

// Quem saiu da tela no meio não é levado a lugar nenhum: a tela guardada volta ao começo.
const voltarAoComeco = () => {
  estado.value = 'inicio';
  paginas.value = [];
  escolhida.value = null;
  acabouDeEntrar.value = '';
};

const { preloadSdk, loginWithPermissions, fetchPages } =
  useFacebookPageConnect();
const esperar = ms =>
  new Promise(resolve => {
    setTimeout(resolve, ms);
  });
// Um pedido pode ficar pendurado sem resposta nem erro: passado o prazo, conta como sem resposta.
const SEM_RESPOSTA = 'SemResposta';
const comPrazo = (pedido, ms) =>
  Promise.race([
    pedido,
    esperar(ms).then(() => {
      throw Object.assign(new Error(SEM_RESPOSTA), { name: SEM_RESPOSTA });
    }),
  ]);

// O Facebook carregado antes do toque: com ele já na página, o navegador abre a janela sem tratar como propaganda. Um
// bloqueador pode deixar o pedido sem resposta, então a espera tem fim. Devolve o estado da falha, ou '' se carregou.
const ESPERA_DO_FACEBOOK = 15 * 1000;
let travou = false;
const prepararFacebook = async () => {
  try {
    await comPrazo(preloadSdk(), ESPERA_DO_FACEBOOK);
    return '';
  } catch (erro) {
    travou = erro?.name === SEM_RESPOSTA;
    return erro?.name === FACEBOOK_NOT_CONFIGURED ? 'fora' : 'nao-carregou';
  }
};

// A Meta às vezes falha uma vez e responde na seguinte: a tela tenta de novo sozinha antes de pedir outro toque.
const ESPERA_DAS_PAGINAS = 30 * 1000;
const pedirPaginas = async chave => {
  try {
    return await comPrazo(fetchPages(chave), ESPERA_DAS_PAGINAS);
  } catch (erro) {
    if (erro?.name === SEM_RESPOSTA) throw erro;
    await esperar(2000);
    return comPrazo(fetchPages(chave), ESPERA_DAS_PAGINAS);
  }
};
const buscarPaginas = async chave => {
  chaveDaEntrada = chave;
  estado.value = 'buscando';
  const resposta = await pedirPaginas(chave).catch(() => null);
  if (!naTela()) {
    voltarAoComeco();
    return;
  }
  if (!resposta) {
    buscasSemResposta.value += 1;
    estado.value = 'nao-buscou';
    return;
  }
  buscasSemResposta.value = 0;
  chaveDoUsuario = resposta.userAccessToken;
  paginas.value = resposta.pages || [];
  acabouDeEntrar.value = '';
  // A Página já conectada leva ao canal dela: sem ele na lista guardada, busca a lista.
  if (paginas.value.some(pagina => pagina.exists && !caixaDaPagina(pagina)))
    store.dispatch('inboxes/get');
  estado.value = paginas.value.length ? 'escolher' : 'nenhuma';
};

// O que o Facebook precisa liberar para as mensagens chegarem: ler e responder, e avisar o painel de cada mensagem.
const PRECISA = ['pages_messaging', 'pages_manage_metadata'];
// Cada janela aberta é uma vez. A que ficou para trás e terminou vale igual; a que fechou só conta se for a última.
let vezDaJanela = 0;
let pedirDeNovo = false;
const abrirJanela = async () => {
  vezDaJanela += 1;
  const minhaVez = vezDaJanela;
  estado.value = 'janela';
  let entrada;
  try {
    entrada = await loginWithPermissions({ askAgain: pedirDeNovo });
  } catch {
    estado.value = 'nao-carregou';
    return;
  }
  if (!['janela', 'fechou'].includes(estado.value)) return;
  if (!naTela()) {
    voltarAoComeco();
    return;
  }
  if (!entrada) {
    if (minhaVez === vezDaJanela) estado.value = 'fechou';
    return;
  }
  if (
    entrada.granted &&
    PRECISA.some(permissao => !entrada.granted.includes(permissao))
  ) {
    estado.value = 'faltou';
    return;
  }
  // Entrada nova, conta nova: se a lista não vier, dá para buscar outra vez com ela.
  buscasSemResposta.value = 0;
  await buscarPaginas(entrada.token);
};
const { naoVeAJanela, abrirAJanelaDeNovo } = useJanelaEscondida(
  computed(() => estado.value === 'janela'),
  abrirJanela
);

// `deNovo`: o Facebook volta a perguntar o que ficou desmarcado (a permissão ou a Página).
const entrar = async ({ deNovo = false } = {}) => {
  if (['abrindo', 'janela'].includes(estado.value)) return;
  pedirDeNovo = deNovo;
  estado.value = 'abrindo';
  const falha = await prepararFacebook();
  if (falha) {
    estado.value = falha;
    return;
  }
  if (naTela()) await abrirJanela();
  else voltarAoComeco();
};
const carregarDeNovo = async () => {
  // O pedido travado continua na página, e outro esperaria por ele: só a página nova começa do zero.
  if (travou) {
    window.location.reload();
    return;
  }
  estado.value = 'abrindo';
  estado.value = (await prepararFacebook()) || 'inicio';
};

// A lista de canais, com prazo. Pendurada, ela deixaria a loja em "buscando", e as configurações do canal, abertas pelo
// Pronto, só girando: vencido o prazo, a tela solta essa marca e segue com o que já está guardado.
const atualizarCanais = () =>
  comPrazo(store.dispatch('inboxes/get'), 10000).catch(() =>
    store.commit('inboxes/SET_INBOXES_UI_FLAG', { isFetching: false })
  );

const quemAtende = id =>
  rotaDoPasso({ ...route, query: {} }, ROTAS.QUEM, Number(id));
const canalCriado = ref(null);
const seguir = async id => {
  // Quem atende lê o canal inteiro; se a lista não vier, o resumo que a criação devolveu já basta.
  await atualizarCanais();
  if (!naTela()) {
    voltarAoComeco();
    return;
  }
  canalCriado.value = id;
  try {
    // O roteador que recusa a ida devolve a recusa, em vez de falhar.
    const recusa = await router.replace(quemAtende(id));
    if (recusa) estado.value = 'falta-abrir';
  } catch {
    // O canal existe, e só a próxima tela não abriu (a internet caiu, o painel foi atualizado).
    estado.value = 'falta-abrir';
  }
};
const abrirQuemAtende = () =>
  window.location.assign(router.resolve(quemAtende(canalCriado.value)).href);

// O canal da Página na lista, buscada agora. `porUmTempo`: o pedido ficou sem resposta e pode terminar daqui a pouco.
const A_CADA = 5 * 1000;
const VEZES = 7;
const acharCanal = async (pagina, porUmTempo) => {
  for (let vez = 0; vez < (porUmTempo ? VEZES : 1); vez += 1) {
    // eslint-disable-next-line no-await-in-loop
    if (vez) await esperar(A_CADA);
    // eslint-disable-next-line no-await-in-loop
    await atualizarCanais();
    // Mesmo sem a lista: a resposta da criação pode ter chegado depois do prazo, e aí o canal já está guardado.
    const caixa = caixaDaPagina(pagina);
    if (caixa) return caixa;
    if (!naTela()) return null;
  }
  return null;
};
// Canal sem ninguém na equipe é conexão que parou no meio (o pedido ficou sem resposta, ou o servidor gravou e falhou logo
// depois): falta Quem atende. Se a equipe não vier, também: Quem atende busca de novo e mostra quem já está marcado.
const semEquipe = async id => {
  try {
    const { data } = await comPrazo(InboxMembersAPI.show(id), 10000);
    return !data.payload.length;
  } catch {
    return true;
  }
};
const tratarFalha = async (pagina, erro) => {
  const { status, data } = erro?.response || {};
  if (status === 402) {
    estado.value = 'limite';
    return;
  }
  const ficouSemResposta = !status || [502, 504].includes(status);
  // Se a Página já é canal, ele existe: vale buscar até ele aparecer na lista.
  const jaEraCanal = data?.error_code === 'pagina_ja_conectada';
  const caixa = await acharCanal(pagina, ficouSemResposta || jaEraCanal);
  const faltaEquipe = !!caixa && (await semEquipe(caixa.id));
  if (!naTela()) {
    voltarAoComeco();
    return;
  }
  if (faltaEquipe) {
    await seguir(caixa.id);
    return;
  }
  // Outra pessoa (ou outra aba) conectou a mesma Página enquanto esta escolhia.
  if (caixa || jaEraCanal) {
    paginas.value = paginas.value.map(cada =>
      cada.id === pagina.id ? { ...cada, exists: true } : cada
    );
    acabouDeEntrar.value = pagina.id;
    estado.value = 'escolher';
    return;
  }
  falhas.value = {
    ...falhas.value,
    [pagina.id]: (falhas.value[pagina.id] || 0) + 1,
  };
  estado.value = 'nao-terminou';
};
const ESPERA_DO_CANAL = 60 * 1000;
const conectarPagina = async pagina => {
  if (estado.value === 'conectando') return;
  escolhida.value = pagina;
  estado.value = 'conectando';
  let criada;
  try {
    criada = await comPrazo(
      store.dispatch('inboxes/createFBChannel', {
        user_access_token: chaveDoUsuario,
        page_access_token: pagina.access_token,
        page_id: pagina.id,
        inbox_name: pagina.name.trim(),
      }),
      ESPERA_DO_CANAL
    );
    if (!criada?.id) throw new Error('sem canal');
  } catch (erro) {
    await tratarFalha(pagina, erro);
    return;
  }
  await seguir(criada.id);
};

// Passou de uns 20 segundos: a tela diz que demora mais que o normal, para ninguém fechar no meio.
const DEMORANDO = 20 * 1000;
const demorando = ref(false);
let relogio = null;
watch(estado, agora => {
  clearTimeout(relogio);
  demorando.value = false;
  if (agora === 'conectando')
    relogio = setTimeout(() => {
      demorando.value = true;
    }, DEMORANDO);
});
onBeforeUnmount(() => clearTimeout(relogio));

// "Não é esta Página?" desfez o canal e voltou para cá. O sinal é lido do endereço de verdade e apagado em seguida, só
// pela cópia que está na tela: as guardadas também montam a etapa nova, e uma delas o apagaria antes.
const lerVolta = () => {
  if (!naTela()) return;
  if (new URL(window.location.href).searchParams.get('de_novo') !== '1') return;
  estado.value = 'desfez';
  tirarDoEndereco(['de_novo']);
};
onActivated(lerVolta);
onMounted(async () => {
  lerVolta();
  if (props.foraDoAr) return;
  const falha = await prepararFacebook();
  // Quem já tocou no botão espera o preparo do próprio toque.
  if (falha && ['inicio', 'desfez'].includes(estado.value))
    estado.value = falha;
});

const quadro = ref(null);
watch([estado, acabouDeEntrar], async () => {
  await nextTick();
  // O foco vai ao título do que apareceu: o leitor de tela lê o que aconteceu, e nenhum botão fica destacado sem teclado.
  quadro.value
    ?.querySelector('[data-aviso] [data-aviso-titulo], [data-foco]')
    ?.focus();
});

const naoConecta = computed(() => props.foraDoAr || estado.value === 'fora');
const noComeco = computed(() => ['inicio', 'abrindo'].includes(estado.value));
const nomeDaPagina = computed(() => escolhida.value?.name || '');
const livres = computed(() => paginas.value.filter(cada => !cada.exists));
const ESPERAS = {
  janela: 'JANELA',
  buscando: 'BUSCANDO',
  conectando: 'CONECTANDO',
};
const espera = computed(() => {
  if (estado.value === 'conectando' && demorando.value) return 'DEMORANDO';
  return ESPERAS[estado.value] || '';
});
const titulo = computed(() => {
  if (naoConecta.value) return tf('TITULO');
  if (estado.value === 'janela') return tf('JANELA.TELA');
  if (estado.value === 'conectando')
    return tf('CONECTANDO.TELA', { pagina: nomeDaPagina.value });
  if (estado.value === 'desfez') return tf('TROCA.TELA');
  if (estado.value === 'escolher' && acabouDeEntrar.value)
    return tf('ESCOLHER.TELA_JA');
  if (estado.value === 'escolher' && livres.value.length)
    return paginas.value.length === 1
      ? tf('ESCOLHER.TELA_UMA')
      : tf('ESCOLHER.TELA');
  return tf('TITULO');
});
// '' | '_RENOVAR' | '_SUPORTE': o fim da chave dos textos de "não terminou".
const vezDaFalha = computed(() => {
  const vezes = falhas.value[escolhida.value?.id] || 0;
  if (vezes > 2) return '_SUPORTE';
  return vezes > 1 ? '_RENOVAR' : '';
});
const buscarOutraVez = computed(
  () => estado.value === 'nao-buscou' && buscasSemResposta.value === 1
);
const textoDaEntrada = computed(() => {
  if (estado.value === 'faltou') return tf('FALTOU.TEXTO');
  return buscarOutraVez.value
    ? tf('NAO_BUSCOU.TEXTO')
    : tf('NAO_BUSCOU.TEXTO_ENTRAR');
});
const APOIO = {
  desfez: 'TROCA.TELA_APOIO_SAIU',
  janela: 'JANELA.APOIO',
  fechou: 'NADA_FOI_CRIADO',
  'nao-carregou': 'NADA_FOI_CRIADO',
  faltou: 'FALTOU.APOIO',
  buscando: 'BUSCANDO.APOIO',
  'nao-buscou': 'NADA_FOI_CRIADO',
  nenhuma: 'NADA_FOI_CRIADO',
  conectando: 'CONECTANDO.APOIO',
  'falta-abrir': 'FALTA_ABRIR.APOIO',
  limite: 'NADA_FOI_CRIADO',
};
const apoio = computed(() => {
  if (naoConecta.value) return tf('FORA.APOIO');
  if (estado.value === 'escolher' && acabouDeEntrar.value)
    return tf('ESCOLHER.APOIO_JA');
  if (estado.value === 'escolher')
    return livres.value.length
      ? tf('ESCOLHER.APOIO')
      : tf('ESCOLHER.APOIO_TODAS');
  if (estado.value === 'nao-terminou')
    return tf(`NAO_TERMINOU.APOIO${vezDaFalha.value}`);
  return tf(APOIO[estado.value] || 'INICIO.APOIO');
});
</script>

<template>
  <MolduraDaJornada
    :passo="1"
    canal="facebook"
    :titulo="titulo"
    volta-para-a-escolha
  >
    <template #apoio>
      <p>{{ apoio }}</p>
    </template>

    <section
      ref="quadro"
      data-conectar-facebook
      :data-estado="naoConecta ? 'fora' : estado"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        v-if="naoConecta"
        data-fora
        alerta
        :titulo="tf('FORA.TITULO')"
        :texto="tf('FORA.TEXTO')"
      >
        <template #acoes>
          <PedirAjudaAEquipe :prefixo="AJUDA" motivo="FORA" principal />
          <BotaoDaJornada
            data-voltar-aos-canais
            secundario
            :para="listaDeCanais"
            :rotulo="tf('FORA.VOLTAR')"
          />
        </template>
      </AvisoDaJornada>

      <!-- "Não é esta Página?" desfez o canal. Quem abre a janela é a pessoa: a que abre sozinha, o navegador bloqueia. -->
      <AvisoDaJornada
        v-else-if="estado === 'desfez'"
        data-desfez
        tom="verde"
        :titulo="tf('TROCA.DESFEITA')"
      >
        <I18nT
          keypath="CONECTAR_META.FACEBOOK.TROCA.DICA"
          tag="p"
          class="m-0 text-base leading-relaxed text-n-slate-12"
        >
          <template #trocar>
            <strong class="font-semibold">{{ tf('TROCA.TROCAR') }}</strong>
          </template>
        </I18nT>
        <template #acoes>
          <BotaoDaJornada
            data-entrar-de-novo
            icone="i-ri-facebook-circle-fill"
            :rotulo="tf('INICIO.BOTAO')"
            @click="entrar({ deNovo: true })"
          />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="espera"
        :data-esperando="estado"
        :data-demorando="demorando || undefined"
        tom="azul"
        girando
        :titulo="tf(`${espera}.TITULO`, { pagina: nomeDaPagina })"
        :texto="tf(`${espera}.TEXTO`)"
      >
        <template v-if="estado === 'janela' && naoVeAJanela" #rodape>
          <div data-nao-ve-a-janela class="flex flex-col gap-3">
            <p class="m-0 text-base leading-relaxed text-n-slate-12">
              {{ tf('JANELA.NAO_VE') }}
            </p>
            <div class="flex flex-col sm:flex-row">
              <BotaoDaJornada
                data-abrir-de-novo
                secundario
                icone="i-ri-facebook-circle-fill"
                :rotulo="tf('FECHOU.BOTAO')"
                @click="abrirAJanelaDeNovo"
              />
            </div>
          </div>
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'fechou'"
        data-fechou
        alerta
        :titulo="tf('FECHOU.TITULO')"
        :texto="tf('FECHOU.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-abrir-de-novo
            icone="i-ri-facebook-circle-fill"
            :rotulo="tf('FECHOU.BOTAO')"
            @click="entrar({ deNovo: pedirDeNovo })"
          />
          <BotaoDaJornada
            v-if="paginas.length"
            data-voltar-as-paginas
            secundario
            :rotulo="tf('FECHOU.VOLTAR')"
            @click="estado = 'escolher'"
          />
          <PedirAjudaAEquipe :prefixo="AJUDA" motivo="FECHOU" discreto />
        </template>
        <template #rodape>
          <p class="m-0 text-base leading-relaxed text-n-slate-12">
            <strong class="font-semibold">{{ tf('INICIO.OUTRA') }}</strong>
            {{ tf('INICIO.OUTRA_TEXTO') }}
          </p>
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'nao-carregou'"
        data-nao-carregou
        alerta
        :titulo="tf('NAO_CARREGOU.TITULO')"
        :texto="tf('NAO_CARREGOU.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-carregar-de-novo
            icone="i-lucide-refresh-cw"
            :rotulo="tf('NAO_CARREGOU.BOTAO')"
            @click="carregarDeNovo"
          />
          <PedirAjudaAEquipe :prefixo="AJUDA" motivo="NAO_CARREGOU" discreto />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'faltou' || estado === 'nao-buscou'"
        :data-entrar-outra-vez="estado"
        alerta
        :titulo="
          estado === 'faltou' ? tf('FALTOU.TITULO') : tf('NAO_BUSCOU.TITULO')
        "
        :texto="textoDaEntrada"
      >
        <template #acoes>
          <BotaoDaJornada
            v-if="buscarOutraVez"
            data-buscar-de-novo
            icone="i-lucide-refresh-cw"
            :rotulo="tf('NAO_BUSCOU.BOTAO')"
            @click="buscarPaginas(chaveDaEntrada)"
          />
          <BotaoDaJornada
            v-else
            data-entrar-de-novo
            icone="i-ri-facebook-circle-fill"
            :rotulo="tf('ENTRAR_DE_NOVO')"
            @click="entrar({ deNovo: estado === 'faltou' })"
          />
          <PedirAjudaAEquipe
            :prefixo="AJUDA"
            :motivo="estado === 'faltou' ? 'FALTOU' : 'NAO_BUSCOU'"
            discreto
          />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'nenhuma'"
        data-nenhuma
        alerta
        :titulo="tf('NENHUMA.TITULO')"
        :texto="tf('NENHUMA.TEXTO')"
      >
        <ul
          class="flex flex-col gap-2 p-0 m-0 text-base leading-relaxed list-disc ps-6 text-n-slate-12"
        >
          <li v-for="caso in ['DESMARCADA', 'NAO_CUIDA', 'SEM']" :key="caso">
            <strong class="font-semibold">{{ tf(`NENHUMA.${caso}`) }}</strong>
            {{ tf(`NENHUMA.${caso}_TEXTO`) }}
            <a
              v-if="caso === 'SEM'"
              href="https://www.facebook.com/pages/create"
              target="_blank"
              rel="noopener noreferrer"
              data-criar-pagina
              class="flex items-center text-base font-semibold underline rounded w-fit min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            >
              {{ tf('NENHUMA.CRIAR') }}
              <span
                class="i-lucide-external-link size-4 ms-1 shrink-0"
                aria-hidden="true"
              />
            </a>
          </li>
        </ul>
        <template #acoes>
          <BotaoDaJornada
            data-entrar-de-novo
            icone="i-ri-facebook-circle-fill"
            :rotulo="tf('ENTRAR_DE_NOVO')"
            @click="entrar({ deNovo: true })"
          />
          <PedirAjudaAEquipe :prefixo="AJUDA" motivo="NENHUMA" discreto />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'nao-terminou'"
        data-nao-terminou
        alerta
        :titulo="tf('NAO_TERMINOU.TITULO', { pagina: nomeDaPagina })"
        :texto="tf(`NAO_TERMINOU.TEXTO${vezDaFalha}`)"
      >
        <template #acoes>
          <PedirAjudaAEquipe
            v-if="vezDaFalha === '_SUPORTE'"
            :prefixo="AJUDA"
            motivo="NAO_TERMINOU"
            :linhas="[tf('AJUDA.PAGINA', { pagina: nomeDaPagina })]"
            principal
          />
          <BotaoDaJornada
            v-if="vezDaFalha"
            data-entrar-de-novo
            :secundario="vezDaFalha === '_SUPORTE'"
            icone="i-ri-facebook-circle-fill"
            :rotulo="tf('ENTRAR_DE_NOVO')"
            @click="entrar()"
          />
          <BotaoDaJornada
            v-else
            data-tentar-de-novo
            icone="i-lucide-refresh-cw"
            :rotulo="tf('NAO_TERMINOU.BOTAO')"
            @click="conectarPagina(escolhida)"
          />
          <PedirAjudaAEquipe
            v-if="vezDaFalha !== '_SUPORTE'"
            :prefixo="AJUDA"
            motivo="NAO_TERMINOU"
            :linhas="[tf('AJUDA.PAGINA', { pagina: nomeDaPagina })]"
            discreto
          />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'falta-abrir'"
        data-falta-abrir
        tom="verde"
        :titulo="tf('QUEM.CONECTOU', { perfil: nomeDaPagina })"
        :texto="tf('FALTA_ABRIR.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-abrir-quem-atende
            seta
            :rotulo="tf('FALTA_ABRIR.BOTAO')"
            @click="abrirQuemAtende"
          />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'limite'"
        data-limite
        alerta
        :titulo="tf('LIMITE.TITULO')"
        :texto="admin ? tf('LIMITE.TEXTO') : tf('LIMITE.TEXTO_SEM_ADMIN')"
      >
        <template #acoes>
          <BotaoDaJornada
            v-if="admin"
            data-ver-o-plano
            :para="plano"
            :rotulo="tf('LIMITE.VER_PLANO')"
          />
          <BotaoDaJornada
            data-ver-os-canais
            :secundario="admin"
            :para="listaDeCanais"
            :rotulo="tf('LIMITE.VER_CANAIS')"
          />
        </template>
      </AvisoDaJornada>

      <EscolherPagina
        v-else-if="estado === 'escolher'"
        :paginas="paginasNaTela"
        :acabou-de-entrar="acabouDeEntrar"
        @conectar="conectarPagina"
        @outra="acabouDeEntrar = ''"
        @entrar-de-novo="entrar({ deNovo: true })"
      />

      <template v-else-if="noComeco">
        <p class="m-0 text-lg font-medium leading-relaxed text-n-slate-12">
          {{ tf('INICIO.QUEM') }}
        </p>
        <!-- O que vai acontecer, em ordem: números, não ✓, porque nada disso aconteceu ainda. -->
        <ol
          data-o-que-acontece
          :aria-label="tf('INICIO.PASSOS_NOME')"
          class="flex flex-col gap-3 p-0 m-0 list-none"
        >
          <li
            v-for="(passo, indice) in ['ABRE', 'MARQUE', 'VOLTA']"
            :key="passo"
            class="flex items-start gap-3"
          >
            <span
              class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-7 bg-n-alpha-2 text-n-slate-12 ring-1 ring-inset ring-n-slate-6"
              aria-hidden="true"
            >
              {{ indice + 1 }}
            </span>
            <span class="text-base leading-relaxed text-n-slate-12 pt-0.5">
              {{ tf(`INICIO.${passo}`) }}
            </span>
          </li>
        </ol>

        <MostrarMais :rotulo="tf('INICIO.VER_LIBERA')">
          <template
            v-for="lista in [
              { titulo: 'TITULO', itens: ['LER', 'PAGINAS'] },
              {
                titulo: 'NAO_TITULO',
                itens: ['PESSOAIS', 'PUBLICAR', 'SENHA'],
              },
            ]"
            :key="lista.titulo"
          >
            <p class="m-0 mt-2 text-base font-semibold text-n-slate-12">
              {{ tf(`INICIO.LIBERA.${lista.titulo}`) }}
            </p>
            <ul
              class="flex flex-col gap-1 p-0 m-0 text-base leading-relaxed list-disc ps-6 text-n-slate-12"
            >
              <li v-for="item in lista.itens" :key="item">
                {{ tf(`INICIO.LIBERA.${item}`) }}
              </li>
            </ul>
          </template>
        </MostrarMais>

        <div class="flex flex-col sm:flex-row">
          <BotaoDaJornada
            data-entrar-no-facebook
            icone="i-ri-facebook-circle-fill"
            :carregando="estado === 'abrindo'"
            :rotulo="
              estado === 'abrindo' ? tf('INICIO.ABRINDO') : tf('INICIO.BOTAO')
            "
            @click="entrar()"
          />
        </div>

        <p
          data-outra-pessoa
          class="p-4 m-0 text-base leading-relaxed rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak sm:p-5 text-n-slate-12"
        >
          <strong class="font-semibold">{{ tf('INICIO.OUTRA') }}</strong>
          {{ tf('INICIO.OUTRA_TEXTO') }}
        </p>
      </template>
    </section>
  </MolduraDaJornada>
</template>
