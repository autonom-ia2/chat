<script setup>
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { onBeforeRouteLeave, useRoute, useRouter } from 'vue-router';
import { useRascunhoNaTela } from 'dashboard/components/autonomia/guide/telaEmUso';
import {
  useCanManage,
  usePermissionGranted,
} from 'dashboard/composables/useCanManage';
import { useCrmPermissions } from 'dashboard/routes/dashboard/crm/composables/useCrmPermissions';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import AutomacoesAPI from 'dashboard/api/autonomia/automacoes';
import LivreConfira from '../components/LivreConfira.vue';
import LivreSeletorPasso from '../components/LivreSeletorPasso.vue';
import LivreAlterar from '../components/LivreAlterar.vue';
import LivreLigar from '../components/LivreLigar.vue';
import LivreConfirmarLigar from '../components/LivreConfirmarLigar.vue';
import LivreAvisoDeHorario from '../components/LivreAvisoDeHorario.vue';
import LivreAvisoDeValor from '../components/LivreAvisoDeValor.vue';
import LivreAvisoSemAcesso from '../components/LivreAvisoSemAcesso.vue';
import LivreHistorico from '../components/LivreHistorico.vue';
import LivreEnsaio from '../components/LivreEnsaio.vue';
import LivrePortas from '../components/LivrePortas.vue';
import LivreDatasInvalidas from '../components/LivreDatasInvalidas.vue';
import DialogoDaCasa from 'dashboard/routes/dashboard/settings/funcoesDaEquipe/guiada/DialogoDaCasa.vue';
import {
  carregarCatalogo,
  comAgendas,
  comPermissoes,
  comTextosDaIa,
  doAlvoDoGatilho,
  novoPasso,
  useCatalogo,
} from '../catalogo';
import {
  acharPasso,
  copiar,
  falta,
  inserirPasso,
  novoId,
  receitaVazia,
  tirarPasso,
  trocarPasso,
} from '../receita';
import {
  caminhoDaChave,
  colocar,
  filhasDe,
  grupoEditavel,
  noCaminho,
  porGrupo,
  tirar as tirarCondicao,
  tirarGrupo,
  trocarModoDoGrupo,
  trocarModoDoTopo,
} from '../condicoes';
import { gatilhoDaUrl } from '../gatilhoDaUrl';
import {
  TIPO as EM_OUTRO_REGISTRO,
  alvoDaLista,
  listaDoPasso,
  passosDaExecucao,
} from '../outroRegistro';
import { useEditorLivre } from '../useEditorLivre';
import { oQueLigarFaz } from '../aoLigar';
import { useOpcoesDaConta } from '../useOpcoesDaConta';
import { useGatilhosNovos } from '../useGatilhosNovos';
import { usePodeLerValor } from '../usePodeLerValor';
import { useAgendasDaConta } from '../useAgendasDaConta';
import {
  FLAG as PASSOS_NOVOS,
  comPassosNovos,
} from '../passosNovos/passosNovos';
import { guardarNomesDosPassosNovos } from '../passosNovos/nomesDaConta';
import {
  receitaDaFidelidade,
  requerDaReceita,
} from '../passosNovos/fidelidadeNaAutomacao';

// #2414 F5 — o editor da Automação livre: o "Confira" à esquerda e, ao lado, a
// ação principal (Ligar). A URL diz o painel aberto: ?alterar=<item>,
// ?seletor=<lista>@<posição> e ?tudo=1, para recarregar a página ou mandar o
// endereço e cair no mesmo painel.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const podeMudar = useCanManage('automation_manage');
// G13 (#2670): o passo que manda dados para fora pede a chave de integrações.
// #3100: os da fidelidade ("Dar carimbos", "Mandar cupom") pedem fidelidade_manage.
// Mesma regra do servidor (permission_granted?): administrador ou a função com a
// chave. Chave que não está aqui não libera o passo.
const CHAVES_DOS_PASSOS = {
  integration_manage: usePermissionGranted('integration_manage'),
  fidelidade_manage: usePermissionGranted('fidelidade_manage'),
};
const temChave = chave => Boolean(CHAVES_DOS_PASSOS[chave]?.value);
const { catalogo: doServidor } = useCatalogo();
const { opcoes, atributosDaPeca, atributosDo, carregarOpcoes } =
  useOpcoesDaConta();
const { isCloudFeatureEnabled } = useAccount();
// Protótipo #2931–#2936: com a flag, o catálogo ganha os 6 passos novos. Sem
// ela, é o mesmo objeto do servidor.
const catalogo = computed(() =>
  comPassosNovos(doServidor.value, isCloudFeatureEnabled(PASSOS_NOVOS))
);
// G18: os cards do contato, no "em outro registro", só para quem mexe no funil;
// #2716: o card da conversa, só com a mesma chave.
const { canManagePipelines } = useCrmPermissions();
// #2499: os gatilhos que esta pessoa pode escolher, e os funis e as etapas.
const { gatilhos, escolhasDoGatilho } = useGatilhosNovos(
  isCloudFeatureEnabled,
  catalogo
);
// Protótipo #2931–#2936: a frase do passo novo diz o nome de quem aprova e da
// etapa da lista, com as escolhas que o editor já carregou.
watch(
  () => [opcoes.value, escolhasDoGatilho.value?.etapas],
  ([daConta, etapas]) =>
    guardarNomesDosPassosNovos({
      pessoa: daConta.pessoa,
      time: daConta.time,
      etapas,
    }),
  { immediate: true }
);
const editor = useEditorLivre();
const {
  automacao,
  receita,
  nome,
  estado,
  problemas,
  ocupado,
  conflito,
  nova,
  mudou,
} = editor;

// Ligada, o "Salvar tudo" vale na hora só para quem a ligou; quando outra
// pessoa salva, ela pausa até ser ligada de novo. O bloco (#2933) nunca está
// ligado, mas pausa do mesmo jeito as automações que outras pessoas ligaram e
// que usam ele (o servidor diz quais).
const meuId = useMapGetter('getCurrentUserID');
const avisoDeLigada = computed(() => {
  const pausaria = automacao.value?.bloco_pausaria || [];
  if (pausaria.length)
    return t('AUTOMACAO_LIVRE.EDITOR.BLOCO_PAUSA_OUTRAS', {
      nomes: pausaria.join(', '),
    });
  if (!automacao.value?.ativa) return '';
  return automacao.value.ligada_por?.id === meuId.value
    ? t('AUTOMACAO_LIVRE.EDITOR.LIGADA_AVISO')
    : t('AUTOMACAO_LIVRE.EDITOR.LIGADA_POR_OUTRA');
});

// A frase dos passos (Confira, Ensaio, Histórico) mostra o texto da IA pelo
// rótulo dele, como o "Alterar" (#2679), e o link da agenda pelo nome da
// página (G44).
const { paginas: agendas, carregarAgendas } = useAgendasDaConta();
const catalogoComTextos = computed(() =>
  comAgendas(
    comTextosDaIa(catalogo.value, receita.value.passos, t),
    agendas.value,
    t
  )
);

// O "Alterar" só oferece o valor que o alvo do gatilho alcança (#2499) e que
// a pessoa pode ler (#2597), mais o texto dos passos de IA da receita (#2679)
// e o link de cada página de agendamento que marca (G44).
// O card da conversa, só com a chave de funis (#2716; canManagePipelines).
// G18: dentro do "em outro registro", o do registro em que o ramo roda; a
// lista é a do passo aberto (ou a do novo).
const podeLerValor = usePodeLerValor();
// O passo escolhido no seletor ainda não está na receita: espera o "Salvar".
const passoNovo = ref(null);
const listaDoPainel = () => {
  const chave = String(route.query.alterar || '');
  if (chave === 'novo') return passoNovo.value?.listaId;
  return listaDoPasso(receita.value.passos, chave);
};
const catalogoDoAlvo = computed(() =>
  comAgendas(
    comTextosDaIa(
      doAlvoDoGatilho(
        comPermissoes(catalogo.value, podeLerValor.value),
        receita.value.gatilho?.tipo,
        Boolean(receita.value.gatilho?.conversa_nova),
        canManagePipelines.value,
        alvoDaLista(receita.value.passos, listaDoPainel())
      ),
      passosDaExecucao(receita.value.passos, listaDoPainel()),
      t,
      lista => lista
    ),
    agendas.value,
    t,
    { soAsQueMarcam: true }
  )
);

const seletor = ref(null);
const alterar = ref(null);
const guarda = ref(null);

const tudo = computed(() => route.query.tudo === '1');

// G18: dentro do "em outro registro" não cabe outro (a filha nunca abre netas).
// G25: só as ações que o alvo da lista alcança (o card da conversa é só para
// ler, #2716), como no "Alterar".
const catalogoDoSeletor = computed(() => {
  if (!catalogo.value) return catalogo.value;
  const dentro = alvoDaLista(
    receita.value.passos,
    String(route.query.seletor || '').split('@')[0]
  );
  const { passos } = doAlvoDoGatilho(
    comPermissoes(catalogo.value, podeLerValor.value),
    receita.value.gatilho?.tipo,
    Boolean(receita.value.gatilho?.conversa_nova),
    canManagePipelines.value,
    dentro
  );
  return {
    ...catalogo.value,
    passos: dentro
      ? passos.filter(passo => passo.tipo !== EM_OUTRO_REGISTRO)
      : passos,
  };
});

const mudarUrl = query =>
  router.replace({ query: { ...(tudo.value ? { tudo: '1' } : {}), ...query } });
// Cada painel, ao fechar, tira só a chave dele: o seletor fecha porque a URL
// passou a pedir o "Alterar" do passo escolhido, e isso não pode apagar o pedido.
const fecharPainel = chave => {
  if (!route.query[chave]) return;
  const { [chave]: _fechado, ...resto } = route.query;
  router.replace({ query: resto });
};

// #2498 — Ensaiar (?ensaiar=1): o que a automação faria nas conversas
// recentes, com o rascunho da tela quando há mudança sem salvar.
const ensaiar = computed(() => route.query.ensaiar === '1');
const abrirEnsaio = () =>
  router.replace({ query: { ...route.query, ensaiar: '1' } });

// #2498 — A nova, ainda vazia, começa pelas portas: montar do zero ou uma
// receita pronta (?receita=<chave>), que abre aqui desligada e só vira
// automação ao salvar. Receita que pede flag que a conta não tem não abre.
const doZero = ref(false);
const portas = computed(
  () =>
    nova.value &&
    podeMudar.value &&
    !doZero.value &&
    !receita.value.gatilho &&
    !receita.value.passos.length
);
const receitaPronta = chave => {
  const item = (catalogo.value?.receitas || []).find(r => r.chave === chave);
  const liberada = item && (item.requer || []).every(isCloudFeatureEnabled);
  return liberada ? item : null;
};
// #3100 — os dois avisos do cartão fidelidade (ProgramaPronto) e o "Mandar
// este cupom" (aba Cupons) não moram na porta: chegam pelo endereço
// (?receita=FIDELIDADE_SALDO&unidade=carimbos, ?receita=FIDELIDADE_CUPOM&cupom=7)
// e só abrem com as flags que pedem.
const avisoDaFidelidade = chave => {
  const cupom = Number.parseInt(route.query.cupom, 10);
  const aviso = receitaDaFidelidade(
    chave,
    t,
    route.query.unidade,
    Number.isInteger(cupom) ? cupom : null
  );
  return aviso && requerDaReceita(chave).every(isCloudFeatureEnabled)
    ? aviso
    : null;
};
const usarReceita = async chave => {
  const aviso = avisoDaFidelidade(chave);
  if (aviso) {
    await editor.aplicar(copiar(aviso.receita));
    nome.value = aviso.nome;
    return;
  }
  const item = receitaPronta(chave);
  if (!item) return;
  await editor.aplicar(copiar(item.receita));
  nome.value = t(`AUTOMACAO_LIVRE.RECEITAS.${chave}.NOME`);
  router.replace({ query: { ...route.query, receita: chave } });
};

const alternarTudo = () =>
  router.replace({
    query: { ...route.query, tudo: tudo.value ? undefined : '1' },
  });

const itemDaUrl = chave => {
  const r = receita.value;
  const filtros = r.gatilho?.filtros || [];
  if (chave === 'gatilho') return { tipo: 'gatilho', valor: r.gatilho };
  if (chave === 'novo') return passoNovo.value;
  if (chave.startsWith('condicao@')) {
    if (!r.gatilho) return null;
    const resto = chave.slice('condicao@'.length);
    const gatilho = r.gatilho.tipo;
    const onde = caminhoDaChave(resto);
    if (!onde) return null;
    const { caminho, grupo } = onde;
    // A linha nova de um grupo que existe (3.novo) ou a primeira de um grupo
    // novo (grupo): sem valor, a tela começa a condição do zero.
    const linhaNova = caminho.at(-1) < 0;
    const valor = linhaNova ? null : noCaminho(filtros, caminho);
    const grupoDe =
      caminho.length === 2 ? noCaminho(filtros, [caminho[0]]) : null;
    if (caminho.length === 2 && !grupoEditavel(grupoDe)) return null;
    if (!linhaNova && !valor) return null;
    return {
      tipo: 'condicao',
      indice: caminho[0],
      caminho,
      grupo: Boolean(grupo),
      // A última linha de um grupo: tirar leva o grupo junto.
      ultimaDoGrupo:
        !linhaNova && caminho.length === 2 && filhasDe(grupoDe).length === 1,
      gatilho,
      valor,
    };
  }
  const passo = acharPasso(r.passos, chave);
  return passo ? { tipo: 'passo', valor: passo } : null;
};

const abrirDaUrl = async () => {
  if (estado.value !== 'pronto' || !catalogo.value) return;
  await nextTick();
  const { alterar: chave, seletor: posicao } = route.query;
  if (posicao && podeMudar.value) seletor.value?.open();
  else seletor.value?.close();
  const item = chave && podeMudar.value ? itemDaUrl(String(chave)) : null;
  if (item) alterar.value?.abrir(item);
  else if (chave) mudarUrl({});
};

const posicaoDoSeletor = () => {
  const texto = String(route.query.seletor || '');
  const corte = texto.lastIndexOf('@');
  return {
    listaId: texto.slice(0, corte),
    indice: Number(texto.slice(corte + 1)),
  };
};

const inserir = ({ listaId, indice }) =>
  mudarUrl({ seletor: `${listaId}@${indice}` });

const escolherPasso = entrada => {
  const { listaId, indice } = posicaoDoSeletor();
  const passo = novoPasso(entrada, novoId(receita.value.passos), t);
  passoNovo.value = {
    tipo: 'passo',
    novo: true,
    listaId,
    indice,
    valor: passo,
  };
  mudarUrl({ alterar: 'novo' });
};

const filtrosDe = r => r.gatilho?.filtros || [];
const comFiltros = (r, filtros) => {
  const { filtros: _antes, ...gatilho } = r.gatilho;
  return { ...r, gatilho: filtros.length ? { ...gatilho, filtros } : gatilho };
};

const receitaDoSalvar = ({
  tipo,
  indice,
  caminho,
  grupo,
  novo,
  listaId,
  valor,
}) => {
  const r = receita.value;
  if (tipo === 'gatilho') {
    // O gatilho do painel é inteiro: trocar o tipo não traz de volta a etapa
    // ou o funil do anterior (#2499).
    const comGatilho = { ...r, gatilho: valor };
    return comFiltros(comGatilho, comGatilho.gatilho.filtros || []);
  }
  if (tipo === 'condicao') {
    const filtros = filtrosDe(r);
    const onde = caminho || [indice];
    return comFiltros(
      r,
      grupo ? porGrupo(filtros, valor) : colocar(filtros, onde, valor)
    );
  }
  if (novo)
    return { ...r, passos: inserirPasso(r.passos, listaId, indice, valor) };
  return { ...r, passos: trocarPasso(r.passos, valor) };
};

const receitaDoTirar = ({ tipo, indice, caminho, valor }) => {
  const r = receita.value;
  if (tipo === 'condicao')
    return comFiltros(r, tirarCondicao(filtrosDe(r), caminho || [indice]));
  return { ...r, passos: tirarPasso(r.passos, valor.id) };
};

// A mudança entra no rascunho da tela; vira versão no "Salvar tudo".
const salvar = async item => {
  if (!(await editor.aplicar(receitaDoSalvar(item)))) return;
  passoNovo.value = null;
  alterar.value?.fechar();
};
const tirar = async item => {
  if (await editor.aplicar(receitaDoTirar(item))) alterar.value?.fechar();
};

// #3482: a escolha "todas / pelo menos uma" do topo ou de um grupo vale na hora,
// como o resto do rascunho (vira versão no "Salvar tudo").
const mudarModo = ({ onde, modo }) => {
  const filtros = filtrosDe(receita.value);
  return editor.aplicar(
    comFiltros(
      receita.value,
      onde === 'topo'
        ? trocarModoDoTopo(filtros, modo)
        : trocarModoDoGrupo(filtros, onde, modo)
    )
  );
};
const tirarGrupoInteiro = indice =>
  editor.aplicar(
    comFiltros(receita.value, tirarGrupo(filtrosDe(receita.value), indice))
  );

// O que só está na tela: a nova antes de guardar, ou o rascunho da salva.
// Sair sem salvar perde isso, então a tela pergunta antes.
const naoSalva = computed(() =>
  nova.value
    ? Boolean(receita.value.gatilho || receita.value.passos.length)
    : mudou.value
);
const faltaCompletar = computed(() => Boolean(falta(receita.value)));
const emTeste = computed(() => falta(receita.value) === 'EM_TESTE');
useRascunhoNaTela(() => naoSalva.value);
let responderGuarda = null;
onBeforeRouteLeave(() => {
  if (!podeMudar.value || !naoSalva.value) return true;
  guarda.value?.abrir();
  return new Promise(resolve => {
    responderGuarda = resolve;
  });
});
// Recarregar ou fechar a aba também perde o rascunho: o navegador pergunta.
const avisarAoFechar = evento => {
  if (!podeMudar.value || !naoSalva.value) return;
  evento.preventDefault();
  evento.returnValue = '';
};
onMounted(() => window.addEventListener('beforeunload', avisarAoFechar));
onUnmounted(() => window.removeEventListener('beforeunload', avisarAoFechar));
const responder = sair => {
  responderGuarda?.(sair);
  responderGuarda = null;
};

const voltar = () =>
  router.push({
    name: 'automacoes_lista',
    params: { accountId: route.params.accountId },
  });

// A nova ganhou id (guardou ou ligou): a URL passa a ser a dela.
watch(
  () => automacao.value?.id,
  id => {
    if (id && route.name === 'automacoes_livre_nova')
      router.replace({
        name: 'automacoes_livre_editar',
        params: { ...route.params, id },
      });
  }
);

watch(() => [route.query.alterar, route.query.seletor], abrirDaUrl);

// #2500 C2: o custo de cada passo de IA nos últimos 30 dias, para o cartão do
// "Alterar". É só informação: se não carregar, o cartão fica sem a linha.
// #2574: a nova ainda não tem custo, mas a confirmação do ligar precisa saber
// se quem vê pode ver os custos da conta (`com_valores`) e a estimativa de cada
// tipo de passo de IA.
const custos = ref({ com_valores: false, custos: {} });
const daConta = ({ com_valores: comValores, estimativa }) => ({
  com_valores: comValores,
  custos: {},
  estimativa,
});
const carregarCustos = async id => {
  try {
    custos.value = id
      ? (await AutomacoesAPI.custosDaAutomacao(id)).data
      : daConta((await AutomacoesAPI.custos()).data);
  } catch {
    custos.value = { com_valores: false, custos: {} };
  }
};

// #2574 (F5.4): ligar a que manda mensagem, avisa a equipe ou usa IA pede
// confirmação, com o custo; a que não faz nada disso liga direto.
const confirmarLigar = ref(null);
// #3471: a que olha "dentro do horário" numa caixa sem horário também pede o
// aviso, com o caminho até o horário da caixa (a nova só o recebe depois de
// guardada: o servidor é quem sabe o horário de cada caixa).
const semHorario = computed(() => automacao.value?.sem_horario || []);
// #3474: o filtro de anúncio ou etiqueta que a conta não tem nunca casa; o servidor
// diz quais depois de guardar, e o aviso mostra o que escolher.
const semCorrespondencia = computed(
  () => automacao.value?.sem_correspondencia || []
);
// #3477: quem ligou não pode ver um valor protegido que uma condição usa: ela dá
// "não", e só quem tem a permissão resolve ligando de novo.
const semAcesso = computed(() => automacao.value?.sem_acesso || []);
const pedirLigar = () => {
  if (oQueLigarFaz(receita.value).pede || semHorario.value.length)
    confirmarLigar.value?.abrir();
  else editor.ligar();
};

// Sem o catálogo a tela não sabe desenhar os passos: falha vira o aviso com
// "Tentar de novo", como na lista.
const carregarTudo = async () => {
  try {
    await Promise.all([
      carregarCatalogo({ renovarAnuncios: true }),
      editor.carregar(route.params.id),
    ]);
  } catch {
    estado.value = 'erro';
    return;
  }
  if (nova.value && route.query.receita) await usarReceita(route.query.receita);
  else if (nova.value) {
    // #2414 F6.5: vindo da etapa do funil, a automação nova já nasce com o gatilho dela.
    const gatilho = gatilhoDaUrl(route.query, gatilhos.value);
    if (gatilho) await editor.aplicar({ ...receitaVazia(), gatilho });
  }
  abrirDaUrl();
  carregarCustos(route.params.id);
};

onMounted(() => {
  carregarOpcoes();
  carregarAgendas();
  carregarTudo();
});
</script>

<template>
  <section class="flex flex-col w-full h-full overflow-hidden bg-n-surface-1">
    <main class="flex-1 overflow-y-auto">
      <div
        class="flex flex-col w-full max-w-6xl gap-6 px-5 py-6 mx-auto md:px-8 md:py-8"
      >
        <Button
          data-voltar
          :label="$t('AUTOMACAO_LIVRE.VOLTAR_LISTA')"
          icon="i-lucide-arrow-left"
          slate
          link
          class="self-start min-h-11"
          @click="voltar"
        />

        <div
          v-if="estado === 'carregando' || (estado === 'pronto' && !catalogo)"
          data-carregando
          aria-busy="true"
          class="h-64 rounded-2xl bg-n-alpha-2 animate-pulse"
        />

        <p
          v-else-if="estado === 'nao_achou'"
          data-nao-achou
          role="alert"
          class="p-8 mb-0 text-base border rounded-2xl border-n-weak bg-n-solid-1 text-n-slate-12"
        >
          {{ $t('AUTOMACAO_LIVRE.EDITOR.NAO_ACHOU') }}
        </p>

        <div
          v-else-if="estado === 'erro'"
          data-erro
          role="alert"
          class="flex flex-col items-start gap-4 p-8 border rounded-2xl border-n-weak bg-n-solid-1"
        >
          <p class="mb-0 text-base text-n-slate-12">
            {{ $t('AUTOMACAO_LIVRE.FALHOU') }}
          </p>
          <Button
            :label="$t('AUTOMACAO_LIVRE.LISTA.TENTAR_DE_NOVO')"
            icon="i-lucide-refresh-cw"
            slate
            faded
            class="min-h-11"
            @click="carregarTudo"
          />
        </div>

        <template v-else>
          <Banner v-if="avisoDeLigada" data-ligada role="status" color="slate">
            {{ avisoDeLigada }}
          </Banner>
          <LivreDatasInvalidas :aviso="automacao?.datas_invalidas || null" />

          <header class="flex flex-col gap-2">
            <Input
              v-if="podeMudar"
              v-model="nome"
              data-nome
              :label="$t('AUTOMACAO_LIVRE.EDITOR.NOME')"
              custom-input-class="!text-2xl !font-bold !h-14"
              @blur="editor.renomear"
              @enter="editor.renomear"
            />
            <h1
              v-else
              class="text-3xl font-bold tracking-tight text-n-slate-12"
            >
              {{ nome }}
            </h1>
            <p v-if="automacao?.versao" class="mb-0 text-sm text-n-slate-11">
              {{
                $t('AUTOMACAO_LIVRE.EDITOR.VERSAO', {
                  n: automacao.versao.numero,
                })
              }}
            </p>
          </header>

          <div
            v-if="conflito"
            data-conflito
            role="alert"
            class="sticky top-0 z-10 flex flex-col gap-3 p-4 shadow-lg md:flex-row md:items-center rounded-2xl bg-n-ruby-3 text-n-ruby-12"
          >
            <p class="flex-1 mb-0 text-[0.9375rem] font-medium">
              {{
                mudou
                  ? $t('AUTOMACAO_LIVRE.EDITOR.CONFLITO')
                  : $t('AUTOMACAO_LIVRE.MUDOU')
              }}
            </p>
            <Button
              data-ver-nova
              :label="$t('AUTOMACAO_LIVRE.EDITOR.VER_NOVA')"
              icon="i-lucide-refresh-cw"
              ruby
              class="min-h-11"
              @click="editor.verNova"
            />
          </div>

          <div
            v-else-if="!nova && naoSalva"
            data-rascunho
            role="status"
            class="sticky top-0 z-10 flex flex-col gap-3 p-4 shadow-lg md:flex-row md:items-center rounded-2xl bg-n-amber-3 text-n-amber-12"
          >
            <div class="flex flex-col flex-1 gap-1">
              <p class="mb-0 text-[0.9375rem] font-medium">
                {{ $t('AUTOMACAO_LIVRE.EDITOR.RASCUNHO') }}
              </p>
              <p v-if="faltaCompletar" data-nao-salva class="mb-0 text-sm">
                {{
                  emTeste
                    ? $t('AUTOMACAO_LIVRE.PASSOS_NOVOS.EM_TESTE')
                    : $t('AUTOMACAO_LIVRE.EDITOR.NAO_SALVA')
                }}
              </p>
            </div>
            <div class="flex flex-wrap items-center gap-2">
              <Button
                data-descartar
                :label="$t('AUTOMACAO_LIVRE.EDITOR.DESCARTAR')"
                slate
                link
                class="min-h-11"
                :disabled="ocupado"
                @click="editor.descartar"
              />
              <Button
                data-salvar-tudo
                :label="$t('AUTOMACAO_LIVRE.EDITOR.SALVAR_TUDO')"
                icon="i-lucide-save"
                class="min-h-11"
                :disabled="faltaCompletar || ocupado"
                @click="editor.salvarTudo"
              />
            </div>
          </div>

          <div
            v-if="problemas.length"
            data-problemas
            role="alert"
            class="flex flex-col gap-2 p-4 rounded-2xl bg-n-ruby-2 text-n-ruby-11"
          >
            <p class="mb-0 font-semibold">
              {{ $t('AUTOMACAO_LIVRE.EDITOR.PROBLEMAS') }}
            </p>
            <ul class="flex flex-col gap-1 m-0 ps-5">
              <li v-for="problema in problemas" :key="problema">
                {{ problema }}
              </li>
            </ul>
          </div>

          <LivreAvisoDeHorario v-if="semHorario.length" :caixas="semHorario" />
          <LivreAvisoSemAcesso v-if="semAcesso.length" :tipos="semAcesso" />
          <LivreAvisoDeValor
            v-if="semCorrespondencia.length"
            :avisos="semCorrespondencia"
          />

          <LivrePortas
            v-if="portas && catalogo"
            :receitas="catalogo.receitas"
            :liberado="isCloudFeatureEnabled"
            @receita="usarReceita"
            @zero="doZero = true"
          />
          <div
            v-else
            class="grid gap-8 lg:grid-cols-[minmax(0,1fr)_20rem] items-start"
          >
            <div class="flex flex-col gap-4">
              <LivreConfira
                :receita="receita"
                :catalogo="catalogoComTextos"
                :nomes-do-gatilho="escolhasDoGatilho.nomes"
                :pode-mudar="podeMudar && !ocupado && !conflito"
                :so-leitura="!podeMudar"
                :tudo="tudo"
                @alterar="chave => mudarUrl({ alterar: chave })"
                @inserir="inserir"
                @modo="mudarModo"
                @tirar-grupo="tirarGrupoInteiro"
              />
              <Button
                data-mostrar-tudo
                :label="
                  tudo
                    ? $t('AUTOMACAO_LIVRE.EDITOR.MOSTRAR_MENOS')
                    : $t('AUTOMACAO_LIVRE.EDITOR.MOSTRAR_TUDO')
                "
                :icon="
                  tudo
                    ? 'i-lucide-chevrons-down-up'
                    : 'i-lucide-chevrons-up-down'
                "
                slate
                link
                class="self-start min-h-11"
                @click="alternarTudo"
              />
              <LivreHistorico
                v-if="automacao?.id && catalogo"
                :automacao-id="automacao.id"
                :catalogo="catalogoComTextos"
                :account-id="Number(route.params.accountId)"
                :receita-ativa="automacao.versao?.receita || null"
                :pode-mudar="podeMudar"
              />
            </div>
            <aside class="flex flex-col gap-3 lg:sticky lg:top-6">
              <LivreLigar
                :ativa="Boolean(automacao?.ativa)"
                :receita="receita"
                :nova="nova"
                :pode-mudar="podeMudar"
                :ocupado="ocupado"
                :conflito="conflito"
                :pausa="automacao?.pausa || null"
                @ligar="pedirLigar"
                @guardar="editor.guardar"
                @desligar="editor.desligar"
              />
              <Button
                data-ensaiar
                :label="
                  automacao?.ativa
                    ? $t('AUTOMACAO_LIVRE.ENSAIO.BOTAO')
                    : $t('AUTOMACAO_LIVRE.ENSAIO.BOTAO_ANTES')
                "
                icon="i-lucide-flask-conical"
                slate
                faded
                class="w-full min-h-11"
                :disabled="!receita.gatilho"
                @click="abrirEnsaio"
              />
              <p v-if="!nova" class="mb-0 text-sm text-n-slate-11">
                {{ $t('AUTOMACAO_LIVRE.EDITOR.NO_MEIO') }}
              </p>
            </aside>
          </div>

          <LivreEnsaio
            v-if="ensaiar && catalogo && receita.gatilho"
            :automacao-id="automacao?.id ?? null"
            :receita="receita"
            :rascunho="mudou"
            :catalogo="catalogoComTextos"
            @fechar="fecharPainel('ensaiar')"
          />

          <template v-if="catalogo && podeMudar">
            <LivreSeletorPasso
              ref="seletor"
              :catalogo="catalogoDoSeletor"
              :liberado="isCloudFeatureEnabled"
              :tem-chave="temChave"
              @escolher="escolherPasso"
              @close="fecharPainel('seletor')"
            />
            <LivreAlterar
              ref="alterar"
              :catalogo="catalogoDoAlvo"
              :opcoes="opcoes"
              :atributos-da-peca="atributosDaPeca"
              :atributos-do="atributosDo"
              :receita-do-teste="receitaDoSalvar"
              :automacao-id="automacao?.id ?? null"
              :custos="custos"
              :gatilhos="gatilhos"
              :escolhas-do-gatilho="{
                ...escolhasDoGatilho,
                caixas: opcoes.caixaDaConversa,
              }"
              :pode-ler-cards="canManagePipelines"
              @salvar="salvar"
              @tirar="tirar"
              @close="fecharPainel('alterar')"
            />
          </template>
          <DialogoDaCasa
            ref="guarda"
            tipo="destrutivo"
            icone="i-lucide-door-open"
            :titulo="$t('AUTOMACAO_LIVRE.EDITOR.SAIR.TITULO')"
            :texto="$t('AUTOMACAO_LIVRE.EDITOR.SAIR.TEXTO')"
            :seguro="$t('AUTOMACAO_LIVRE.EDITOR.SAIR.CONTINUAR')"
            :acao="$t('AUTOMACAO_LIVRE.EDITOR.SAIR.SAIR')"
            @seguro="responder(false)"
            @acao="responder(true)"
          />
          <LivreConfirmarLigar
            ref="confirmarLigar"
            :receita="receita"
            :custos="custos"
            :sem-horario="semHorario"
            @ligar="editor.ligar"
          />
        </template>
      </div>
    </main>
  </section>
</template>
