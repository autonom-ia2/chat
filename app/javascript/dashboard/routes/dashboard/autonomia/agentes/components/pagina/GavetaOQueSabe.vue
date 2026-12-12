<script setup>
import { computed, nextTick, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import AgenteGaveta from '../AgenteGaveta.vue';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import MaterialLinha from './MaterialLinha.vue';
import PerguntasParaConferir from './PerguntasParaConferir.vue';
import DialogoAcao from './DialogoAcao.vue';
import UmProblemaPorVez from './UmProblemaPorVez.vue';
import {
  passaDoTeto,
  tetoEmMb,
  MAX_FOTO,
  MAX_FONTES,
  enderecoDoSite,
  nomeDaFonte,
} from '../../utils/pagina';
import {
  ESTADO_MATERIAL,
  estadoDoMaterial,
} from '../../utils/estadoDoMaterial';
import { TETO_DA_RELEITURA_MS } from 'dashboard/store/modules/autonomiaSources';
import { descritorDe } from '../../constants/contratados';
import { esperaAteANovaLeitura } from '../../utils/motivoDaFonte';
import {
  TETO_DE_PAGINAS,
  continuadosNaLista,
  nomeDaPagina,
  siteLido,
} from '../../utils/siteLido';

// #1181 PR3 (protótipo T09) — "O que {nome} sabe": o resumo, os arquivos e sites (lendo, pronto ou
// não consegui ler) e, para quem gerencia, mandar arquivo (até 25 ou 50 MB, conforme o formato) ou site, ler de novo, tirar e
// as perguntas de clientes para conferir. Arquivos são sempre opcionais. A lista vem da página, que
// guarda a última lida da store autonomiaSources: a store se relê a cada 4 s enquanto algo está
// sendo lido e zera a lista antes de cada leitura, o que faria a lista sumir e o foco se perder.
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
  perguntas: { type: Array, default: () => [] },
  fontes: { type: Array, default: () => [] },
  // Só na primeira leitura (as releituras mantêm a lista na tela).
  carregandoFontes: { type: Boolean, default: false },
  erroLer: { type: Boolean, default: false },
  // #1426 — na Fase 2 cada linha mostra o estado real (Lendo → Revisando → Pronto ou Precisa de você). Fora dela, o de
  // hoje.
  fase2: { type: Boolean, default: false },
  // #1426 (4b) — as conferências do material (composables/useConferenciasDoMaterial). Só na Fase 2 e fora da Lia;
  // null: a gaveta fica sem o "um problema por vez".
  conferencias: { type: Object, default: null },
  // #3211 — a base do agente contratado é a oficial da seguradora, mantida pela Autonom.ia: quem gerencia lê a lista,
  // sem mandar, tirar, ler de novo nem conferir perguntas (a API recusa desde a Tarefa 9).
  somenteLeitura: { type: Boolean, default: false },
  // #3532 — o agente aceita mudar conversando: "Contar na conversa" abre "Mudar {nome}" (o mesmo `corrigir`). Sem isso,
  // o caminho de cada material é o arquivo.
  podeContar: { type: Boolean, default: false },
  // #3672/#3675 — a fila do "um problema por vez", calculada pela página (utils/oQuePrecisaDeVoce.js), que conta o
  // tamanho dela no quadro "O que sabe": um cálculo só, num relógio só, e os dois números nunca divergem. Vazia no
  // contratado e fora da Fase 2.
  fila: { type: Array, default: () => [] },
  // O relógio da página (ms): a página que não abriu e o material parado além do teto dependem da hora.
  agora: { type: Number, default: () => Date.now() },
});

const emit = defineEmits([
  'fechar',
  'perguntaResolvida',
  'reler',
  'corrigir',
  // #3543 — "Ler as que faltaram" deu certo: a página tira o site da fila na hora (a continuação ainda não está na lista).
  'continuou',
  // #3675 — os materiais que a pessoa pediu para ler de novo e ainda não voltaram: a página os tira da fila (a leitura é
  // o sistema trabalhando), e o cartão avança na hora.
  'relendo',
]);

const { t } = useI18n();
const store = useStore();
const flagsDasFontes = useMapGetter('autonomiaSources/getUIFlags');
const base = `sabe-${useId()}`;

const adicionando = ref(false);
const site = ref('');
const erroSite = ref('');
const erroArquivo = ref('');
const falhaSalvar = ref(null);
const salvando = ref(false);
const seletor = ref(null);
const substituir = ref(null);
// #3540 — "Mandar o resto em outro arquivo": o material lido em parte que o arquivo escolhido continua.
const continuacao = ref(null);
// #3532 — "Corrigir o endereço": o site que não existe volta ao campo, e o corrigido entra no lugar dele.
const siteASubstituir = ref(null);
const campoSite = ref(null);
const tirando = ref(null);
const dialogoTirar = ref(null);
const botaoArquivo = ref(null);
const blocoAdicionar = ref(null);
const avisoDeMandar = ref(null);

const lista = computed(() => props.fontes || []);
// Quem pode mudar o material: quem gerencia, fora da base só para ler.
const escreve = computed(() => props.podeGerenciar && !props.somenteLeitura);
const fontePorId = id => lista.value.find(fonte => fonte.id === id) || null;
// #3543 — o cartão das páginas de fora de um site lido inteiro leva o site (utils/siteLido.js): o texto e a ação são os
// do site, não os do PDF. Pedido o "Ler as que faltaram", o cartão sai: o site novo já aparece na lista, lendo.
const comContinuacao = computed(() => continuadosNaLista(lista.value));
// #3675 — quem só vê não ganha a fila: os cartões mandam agir, e essa pessoa não tem os botões (a página também não
// mostra o número para ela). No lugar, uma linha diz quem resolve.
const problemas = computed(() => (escreve.value ? props.fila : []));
const quemCuida = computed(() =>
  escreve.value || props.somenteLeitura ? 0 : props.fila.length
);
// #3675 — o cartão que está na tela: a linha do material dele não repete o texto e os botões. Só sai da linha o passo que
// o cartão traz: o da leitura que não serviu (`motivo`) ou o da página do site que não abriu (`caiu`). Um cartão de
// outro problema (duplicado, contradição, páginas de fora) deixa a linha inteira, com as saídas dela.
const PASSO_DO_CARTAO = {
  material: 'motivo',
  ocr: 'motivo',
  vazio: 'motivo',
  sem_cabecalho: 'motivo',
  site_caiu: 'caiu',
};
const cartao = ref({ tipo: '', fontes: [] });
const noCartao = fonte =>
  problemas.value.length > 0 && cartao.value.fontes.includes(fonte.id)
    ? PASSO_DO_CARTAO[cartao.value.tipo] || ''
    : '';
// O estado da linha é o da leitura e da revisão. Duplicado, contradição e páginas de fora não reprovam: o material
// continua em uso e o que pede a pessoa fica no cartão "um problema por vez", não na linha.
const estadoDe = fonte => (props.fase2 ? estadoDoMaterial(fonte) : '');

// #1426 — "Lendo…" ou "Revisando…" parado além do teto da releitura (o worker caiu): a linha libera "Ler de novo",
// para arquivo e foto (o servidor aceita a releitura do que passou do mesmo teto). Só na Fase 2 (estadoDe). O relógio
// anda a cada 30 s com a gaveta aberta, porque a store já parou de reler.
const ESTADOS_QUE_PARAM = [ESTADO_MATERIAL.LENDO, ESTADO_MATERIAL.REVISANDO];
const paradoAlemDoTeto = fonte =>
  ESTADOS_QUE_PARAM.includes(estadoDe(fonte)) &&
  props.agora - Date.parse(fonte.updated_at || '') > TETO_DA_RELEITURA_MS;

// "Além da conversa, {nome} usa estes arquivos e sites…" só quando há arquivo ou site; sem eles, o
// vazio já diz que sabe só o que foi contado.
// #3505 — no contratado, o material é do fornecedor: diz quem cuida dele e onde a corretora conta o que é dela.
const avisoDoContratado = computed(() => {
  const prefixo = descritorDe(props.agente?.contratado?.modelo)?.prefixo;
  return props.somenteLeitura && prefixo
    ? t(`${prefixo}.PAGINA.SABE_OFICIAL`, { nome: props.nome })
    : '';
});

const resumo = computed(() => {
  if (props.agente.knowledge_summary) return props.agente.knowledge_summary;
  return lista.value.length
    ? t('AGENTS.JORNADA.PAGINA.SABE.TEXTO', { nome: props.nome })
    : '';
});

// O aviso do cartão: o que a saída escolhida fez. O cartão passa para o próximo (ou some), e sem o aviso a pessoa não
// saberia se deu certo: ele fica no lugar do cartão, é anunciado (role="status") e recebe o foco, que senão cairia no
// começo da página. #3543 — "Ler as que faltaram"; #3675 — "Ler de novo", o arquivo mandado pelo cartão e o site tirado
// pelo "Já contei". Toda ação nova o apaga.
const avisoDoCartao = ref(null);
const textoDoAviso = ref(null);
const avisar = async (texto, icone) => {
  avisoDoCartao.value = { texto, icone };
  await nextTick();
  textoDoAviso.value?.focus();
};

const salvar = async acao => {
  salvando.value = true;
  falhaSalvar.value = null;
  // Uma ação nova: o aviso da anterior já não vale (e não fica ao lado de um erro desta).
  avisoDoCartao.value = null;
  try {
    await acao();
    adicionando.value = false;
    // Fechou: nenhuma troca de site fica armada para a próxima vez que o campo abrir.
    siteASubstituir.value = null;
  } catch (erro) {
    // #1426 — recusa do servidor (422): a mensagem dele vai para a tela, sem "Tentar de novo" (repetir não adianta).
    if (erro?.status === 422) erroArquivo.value = erro.message;
    else falhaSalvar.value = acao;
  } finally {
    salvando.value = false;
  }
};

// #1426 — na Fase 2, imagem vai como foto (lida por OCR e revisada); fora dela, como hoje.
const ehImagem = arquivo => (arquivo?.type || '').startsWith('image/');
const criar = descritor =>
  store.dispatch('autonomiaSources/create', {
    agentId: props.agente.id,
    descriptor: {
      ...descritor,
      kind: 'knowledge',
      ...(props.fase2 && ehImagem(descritor.file)
        ? { sourceType: 'foto' }
        : {}),
    },
  });

const remover = fonte =>
  store.dispatch('autonomiaSources/remove', {
    agentId: props.agente.id,
    sourceId: fonte.id,
  });

// #3543 — o bloco de mandar fica no topo da gaveta; quem abre pelo "Corrigir o endereço" de uma linha lá embaixo volta
// até ele.
const mostrarAdicionar = () =>
  blocoAdicionar.value?.scrollIntoView?.({
    block: 'start',
    behavior: 'smooth',
  });

const alternarAdicionar = async () => {
  adicionando.value = !adicionando.value;
  siteASubstituir.value = null;
  if (!adicionando.value) return;
  await nextTick();
  mostrarAdicionar();
  botaoArquivo.value?.$el?.focus({ preventScroll: true });
};

// O aviso de mandar fica no topo; a linha que o causou pode estar lá embaixo. `sync`: o mesmo aviso repetido (apagado e
// reposto no mesmo clique) também rola.
watch(
  [falhaSalvar, erroArquivo],
  async ([falha, erro]) => {
    if (!falha && !erro) return;
    await nextTick();
    avisoDeMandar.value?.scrollIntoView?.({
      block: 'nearest',
      behavior: 'smooth',
    });
  },
  { flush: 'sync' }
);

// Ao substituir, o antigo só sai depois de o novo subir; se o novo entrou e o antigo não saiu, "Tentar de novo" só tira
// o antigo (criar de novo duplicaria o material e contaria duas vezes no limite). #3532 — com a base cheia, o servidor
// recusaria o novo (422) antes de o antigo sair: aí o antigo que não está em uso (não deu para ler ou não foi aprovado)
// sai primeiro. O que ainda está em uso (releitura que falhou num material aceito) só sai depois de o novo subir.
const trocarNaGaveta = (trocando, descritor, depois = () => {}) => {
  const cheia = lista.value.length >= MAX_FONTES;
  // O que está em uso não sai antes de o novo subir, e com a base cheia o novo não sobe: o caminho é tirar outro.
  if (trocando?.review?.status === 'accepted' && cheia) {
    erroArquivo.value = t('AGENTS.JORNADA.PAGINA.SABE.LIMITE_TROCA', {
      n: MAX_FONTES,
      nome: props.nome,
      item: nomeDaFonte(trocando),
    });
    return;
  }
  const tirarAntes = Boolean(trocando) && cheia;
  let criado = false;
  let tirado = !trocando;
  salvar(async () => {
    if (tirarAntes && !tirado) {
      await remover(trocando);
      tirado = true;
    }
    if (!criado) {
      await criar(descritor);
      criado = true;
    }
    if (!tirado) {
      await remover(trocando);
      tirado = true;
    }
    depois();
  });
};

// #3675 — o arquivo pedido pelo cartão: ao subir, um aviso diz o que acontece, porque o cartão passa para o próximo.
const arquivoDoCartao = ref(false);
const escolherArquivo = (
  fonteASubstituir = null,
  { doCartao = false, continuaDe = null } = {}
) => {
  substituir.value = fonteASubstituir;
  arquivoDoCartao.value = doCartao;
  continuacao.value = continuaDe;
  seletor.value?.click();
};

const aoEscolherArquivo = evento => {
  const [arquivo] = evento.target.files || [];
  evento.target.value = '';
  if (!arquivo) return;
  erroArquivo.value = '';
  const trocando = substituir.value;
  const doCartao = arquivoDoCartao.value;
  if (passaDoTeto(arquivo)) {
    erroArquivo.value = t('AGENTS.JORNADA.PAGINA.SABE.GRANDE_ATE', {
      mb: tetoEmMb(arquivo.name),
    });
    return;
  }
  if (props.fase2 && ehImagem(arquivo) && arquivo.size > MAX_FOTO) {
    erroArquivo.value = t('AGENTS.JORNADA.PAGINA.SABE.FOTO_GRANDE');
    return;
  }
  if (!trocando && lista.value.length >= MAX_FONTES) {
    erroArquivo.value = t('AGENTS.JORNADA.PAGINA.SABE.LIMITE_ARQUIVO', {
      n: MAX_FONTES,
    });
    return;
  }
  // #3540 — o arquivo que traz o resto de outro tira o cartão daquele assim que chega (o servidor guarda `continua_de`).
  const continuaDe = continuacao.value;
  const descritor = { file: arquivo, ...(continuaDe && { continuaDe }) };
  trocarNaGaveta(trocando, descritor, () => {
    if (continuaDe) emit('continuou', continuaDe);
    if (!doCartao) return;
    // Mandado no lugar de um material, o aviso diz qual saiu: senão ele sumiria da lista sem explicação.
    avisar(
      trocando
        ? t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.AVISO.ARQUIVO_NO_LUGAR', {
            agente: props.nome,
            material: nomeDaFonte(trocando),
          })
        : t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.AVISO.ARQUIVO', {
            agente: props.nome,
          }),
      'i-lucide-file-check'
    );
  });
};

const mandarSite = () => {
  const url = enderecoDoSite(site.value);
  if (!url) {
    erroSite.value = t('AGENTS.JORNADA.PAGINA.SABE.SITE_ERRO');
    return;
  }
  erroSite.value = '';
  erroArquivo.value = '';
  const trocando = siteASubstituir.value;
  if (!trocando && lista.value.length >= MAX_FONTES) {
    erroArquivo.value = t('AGENTS.JORNADA.PAGINA.SABE.LIMITE', {
      n: MAX_FONTES,
    });
    return;
  }
  trocarNaGaveta(trocando, { url }, () => {
    site.value = '';
  });
};

const corrigirEndereco = async fonte => {
  siteASubstituir.value = fonte;
  site.value = fonte.reference;
  erroSite.value = '';
  adicionando.value = true;
  await nextTick();
  mostrarAdicionar();
  campoSite.value?.focus({ preventScroll: true });
};

// #1369 — "Ler de novo": a API aceita o pedido (202) e devolve o site como estava ("Pronto" ou
// "Não consegui ler"); a leitura só começa depois, num job. A linha mostra "Lendo…" até o site
// voltar dela: `synced_at` mudou, ou o servidor disse que estava lendo (pending/processing) e saiu
// disso. Enquanto o servidor ainda não começou, a gaveta pede à página que releia a lista a cada
// 4 s (a store só se relê sozinha quando o servidor já diz que está lendo). Depois de 60 s sem
// começar, a linha volta em silêncio ao estado que o servidor mostra e as releituras param.
// { [id da fonte]: { syncedAt, visto (já viu pending/processing), desde } }
const ESTADOS_LENDO = ['pending', 'processing'];
const RELEITURA_MS = 4000;
const LIMITE_RELEITURA_MS = 60000;
const relendo = ref({});
let relogioReleitura = null;

const situacaoDaLeitura = (fonte, marca) => {
  if ((fonte.synced_at ?? null) !== marca.syncedAt) return 'voltou';
  if (ESTADOS_LENDO.includes(fonte.status)) return 'lendo';
  return marca.visto ? 'voltou' : 'esperando';
};

const proximaMarca = (fonte, agora) => {
  const marca = relendo.value[fonte.id];
  if (!marca) return null;
  const situacao = situacaoDaLeitura(fonte, marca);
  if (situacao === 'voltou') return null;
  if (situacao === 'esperando' && agora - marca.desde >= LIMITE_RELEITURA_MS) {
    return null;
  }
  return { ...marca, visto: marca.visto || situacao === 'lendo' };
};

const agendarReleitura = aoReler => {
  clearTimeout(relogioReleitura);
  relogioReleitura = null;
  const esperando = Object.values(relendo.value).some(marca => !marca.visto);
  if (!esperando) return;
  // A página relê a lista (`reler`): ela guarda a última lista lida (sem piscar a gaveta) e mostra
  // o erro se falhar. Com uma leitura ainda em andamento, este intervalo passa sem pedir outra.
  relogioReleitura = setTimeout(() => {
    relogioReleitura = null;
    if (!flagsDasFontes.value?.fetchingList) emit('reler');
    aoReler();
  }, RELEITURA_MS);
};

const acompanharLeitura = () => {
  const agora = Date.now();
  relendo.value = Object.fromEntries(
    lista.value.flatMap(fonte => {
      const marca = proximaMarca(fonte, agora);
      return marca ? [[fonte.id, marca]] : [];
    })
  );
  agendarReleitura(acompanharLeitura);
};

watch(lista, acompanharLeitura);
onBeforeUnmount(() => clearTimeout(relogioReleitura));
// A página tira da fila o que está sendo lido de novo; fechada a gaveta, a marca some e o material volta a contar.
const idsRelendo = computed(() =>
  lista.value.filter(fonte => fonte.id in relendo.value).map(({ id }) => id)
);
watch(
  () => idsRelendo.value.join(),
  () => emit('relendo', idsRelendo.value)
);
onBeforeUnmount(() => emit('relendo', []));

// #3532 — na hora da nova leitura sozinha, a página relê a lista: sem isso a linha ficaria em "vou tentar de novo às
// 15:40" depois de o material já ter sido lido (a store não relê sozinha um material que falhou).
let relogioDaNovaLeitura = null;
watch(
  lista,
  fontes => {
    clearTimeout(relogioDaNovaLeitura);
    const espera = esperaAteANovaLeitura(fontes);
    relogioDaNovaLeitura =
      espera === null ? null : setTimeout(() => emit('reler'), espera);
  },
  { immediate: true }
);
onBeforeUnmount(() => clearTimeout(relogioDaNovaLeitura));

// #3543 — `soAColada` (só site): "Usar só a página que colei" (true) e "Ler o site todo" (false) relêem o site dizendo
// qual dos dois; sem ele, "Ler de novo" lê como da última vez.
const relerSite = (fonte, { soAColada } = {}) =>
  store
    .dispatch('autonomiaSources/resync', {
      agentId: props.agente.id,
      sourceId: fonte.id,
      ...(soAColada === undefined ? {} : { soAColada }),
    })
    .then(() => {
      relendo.value = {
        ...relendo.value,
        [fonte.id]: {
          syncedAt: fonte.synced_at ?? null,
          visto: false,
          desde: Date.now(),
        },
      };
      acompanharLeitura();
    });

const lerDeNovo = fonte => salvar(() => relerSite(fonte));
const lerOSiteTodo = fonte =>
  salvar(() => relerSite(fonte, { soAColada: false }));

// "Usar só a página que colei" tira conhecimento: pergunta antes, dizendo quantas páginas saem.
const soAColada = ref(null);
const dialogoSoAColada = ref(null);
const outrasPaginas = computed(() =>
  Math.max((siteLido(soAColada.value)?.lidas.length || 1) - 1, 0)
);
// Guardado ao abrir: ao fechar, `soAColada` volta a null antes do fim da animação, e o título ficaria vazio.
const tituloDaColada = ref('');
const pedirSoAColada = fonte => {
  soAColada.value = fonte;
  tituloDaColada.value = nomeDaPagina(siteLido(fonte)?.lidas[0]);
  dialogoSoAColada.value?.abrir();
};
const usarSoAColada = () => relerSite(soAColada.value, { soAColada: true });

// #3675 — `jaContei`: o site que não deixava ler, tirado depois de a pessoa contar na conversa o que havia nele. O
// diálogo diz que nada muda no atendimento (o "Tirar" comum diz que {agente} deixa de usar o que está nele), e depois um
// aviso confirma, porque o cartão e a linha somem.
const tirandoJaContei = ref(false);
const pedirTirar = (fonte, { jaContei = false } = {}) => {
  avisoDoCartao.value = null;
  tirando.value = fonte;
  tirandoJaContei.value = jaContei;
  dialogoTirar.value?.abrir();
};
const pedirJaContei = fonte => pedirTirar(fonte, { jaContei: true });
// #3540 — o "Já contei" também tira o arquivo grande demais, que nunca foi lido.
const tirandoSite = computed(() => tirando.value?.source_type === 'link');

const tirar = async () => {
  const fonte = tirando.value;
  const jaContei = tirandoJaContei.value;
  await remover(fonte);
  if (!jaContei) return;
  avisar(
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.AVISO.TIRADO', {
      agente: props.nome,
      material: nomeDaFonte(fonte),
    }),
    'i-lucide-check'
  );
};

// #1426 (4b) — as saídas do cartão "um problema por vez". Mandar outro troca o material (como no "Mandar outro" da
// linha); mandar novo (páginas de fora) acrescenta um arquivo sem tirar o lido. Escolha que o servidor recusa (o
// problema já mudou): a lista é relida e o aviso fica ao lado.
const resolvendo = ref('');
const erroConferencia = ref('');
const resolver = async (problemaId, escolha) => {
  resolvendo.value = problemaId;
  erroConferencia.value = '';
  avisoDoCartao.value = null;
  try {
    await props.conferencias.resolver(problemaId, escolha);
  } catch (erro) {
    erroConferencia.value =
      erro?.response?.data?.error || t('AGENTS.JORNADA.PAGINA.SABE.ERRO');
    props.conferencias.ler();
  } finally {
    resolvendo.value = '';
  }
};
const mandarOutroDoProblema = id =>
  escolherArquivo(fontePorId(id), { doCartao: true });
const mandarNovoDoProblema = () => escolherArquivo(null, { doCartao: true });
// #3540 — "Já contei o que falta": quem usa confirma antes (o cartão sai de vez, até a próxima leitura do arquivo), e o
// aviso diz com o que {agente} responde agora (`pronto`, do cartão). A recusa do servidor fica no diálogo.
const dialogoJaConteiResto = ref(null);
const contandoResto = ref(null);
const pedirJaConteiResto = (problemaId, pronto) => {
  avisoDoCartao.value = null;
  const problema = problemas.value.find(item => item.id === problemaId);
  contandoResto.value = { problemaId, pronto, nome: problema?.nome || '' };
  dialogoJaConteiResto.value?.abrir();
};
const confirmarJaConteiResto = async () => {
  const { problemaId, pronto } = contandoResto.value;
  await props.conferencias.resolver(problemaId, 'ja_contei');
  avisar(pronto, 'i-lucide-check');
};
const mandarRestoDoProblema = id =>
  escolherArquivo(null, { doCartao: true, continuaDe: id });
// #3543 — "Ler as que faltaram": um site novo, só com as páginas que ficaram de fora deste, entra na lista sem tirar o
// lido. Conta uma vaga, como qualquer site. A página tira o site da fila na hora (`continuou`).
const lerAsQueFaltaram = async (id, problemaId) => {
  const fonte = fontePorId(id);
  if (!fonte || resolvendo.value) return;
  erroArquivo.value = '';
  if (lista.value.length >= MAX_FONTES) {
    erroArquivo.value = t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.LIMITE', {
      n: MAX_FONTES,
    });
    return;
  }
  const faltaram = siteLido(fonte)?.deFora.length || 0;
  resolvendo.value = problemaId;
  await salvar(async () => {
    await criar({ url: fonte.reference, continuaDe: fonte.id });
    emit('continuou', fonte.id);
    await avisar(
      t(
        'AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.LENDO_AS_QUE_FALTARAM',
        { n: faltaram },
        faltaram
      ),
      'i-lucide-globe'
    );
  });
  resolvendo.value = '';
};
// O botão mostra que está pedindo (um segundo toque não pede outra leitura); pedida, o material sai da fila (`relendo`)
// e o cartão avança, com o aviso no lugar dele.
const lerDeNovoDoProblema = async (id, problemaId) => {
  const fonte = fontePorId(id);
  if (!fonte || resolvendo.value) return;
  resolvendo.value = problemaId;
  await salvar(async () => {
    await relerSite(fonte);
    await avisar(
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.AVISO.LER', {
        material: nomeDaFonte(fonte),
      }),
      'i-lucide-rotate-cw'
    );
  });
  resolvendo.value = '';
};
const tirarDoProblema = id => pedirTirar(fontePorId(id));
const jaConteiDoProblema = id => pedirJaContei(fontePorId(id));
const corrigirEnderecoDoProblema = id => corrigirEndereco(fontePorId(id));

// "Tudo certo" só quando as conferências já leram, nada precisa da pessoa e nenhum material ainda está sendo lido ou
// revisado (antes disso, "tudo certo" seria cedo).
const tudoCerto = computed(
  () =>
    Boolean(props.conferencias?.lido.value) &&
    lista.value.length > 0 &&
    !props.fila.length &&
    lista.value.every(fonte => estadoDe(fonte) === ESTADO_MATERIAL.PRONTO)
);
</script>

<template>
  <AgenteGaveta
    :titulo="t('AGENTS.JORNADA.PAGINA.SABE.TITULO', { nome })"
    @fechar="emit('fechar')"
  >
    <p
      v-if="avisoDoContratado"
      data-sabe-oficial
      class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-alpha-2 text-n-slate-12"
    >
      <span
        class="i-lucide-lock size-4 shrink-0 mt-0.5 text-n-slate-11"
        aria-hidden="true"
      />
      {{ avisoDoContratado }}
    </p>
    <p v-if="resumo" data-resumo class="m-0 text-sm text-n-slate-11">
      {{ resumo }}
    </p>

    <!-- #3543 (ajuste 1 do Rodrigo) — o bloco de mandar abre logo abaixo do resumo, antes dos cartões e da lista: no
         celular ele aparece onde a pessoa já está, sem depender de rolagem. -->
    <div
      v-if="escreve && adicionando"
      ref="blocoAdicionar"
      data-adicionar
      class="flex flex-col gap-3 p-4 rounded-2xl bg-n-slate-2 ring-1 ring-inset ring-n-weak"
    >
      <AgenteBotao
        ref="botaoArquivo"
        data-enviar-arquivo
        variante="contorno"
        icone="i-lucide-file-text"
        bloco
        :carregando="salvando"
        @click="escolherArquivo()"
      >
        <span class="flex flex-col text-start">
          <span>{{ t('AGENTS.JORNADA.PAGINA.SABE.ENVIAR_ARQUIVO') }}</span>
          <span class="text-sm font-normal text-n-slate-11">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.ENVIAR_ARQUIVO_TEXTO') }}
          </span>
        </span>
      </AgenteBotao>
      <form class="flex flex-col gap-2" novalidate @submit.prevent="mandarSite">
        <!-- #3543 (diretor de arte, B6) — o rótulo diz o que colar; o título que o repetia saiu. -->
        <label
          :for="`${base}-site`"
          class="flex items-center gap-2 text-sm font-semibold text-n-slate-12"
        >
          <span class="i-lucide-globe size-4" aria-hidden="true" />
          {{ t('AGENTS.JORNADA.PAGINA.SABE.SITE_ROTULO') }}
        </label>
        <div class="flex gap-2">
          <input
            :id="`${base}-site`"
            ref="campoSite"
            v-model="site"
            data-site
            inputmode="url"
            autocomplete="off"
            :aria-invalid="erroSite ? 'true' : undefined"
            :aria-describedby="
              erroSite
                ? `${base}-site-dica ${base}-site-erro`
                : `${base}-site-dica`
            "
            class="flex-1 min-w-0 px-3 text-base rounded-xl min-h-11 bg-n-solid-1 ring-1 ring-inset ring-n-slate-7 border-0 !mb-0 text-n-slate-12"
          />
          <AgenteBotao type="submit" data-mandar-site :carregando="salvando">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.SITE_MANDAR') }}
          </AgenteBotao>
        </div>
        <p
          v-if="erroSite"
          :id="`${base}-site-erro`"
          data-erro-site
          class="m-0 text-sm text-n-ruby-11"
        >
          {{ erroSite }}
        </p>
        <!-- #3543 — nenhuma escolha antes de mandar: a linha só informa. "Usar só a página que colei" fica no "⋯" do
             material pronto, depois de ver o que foi lido. -->
        <p
          :id="`${base}-site-dica`"
          data-site-dica
          class="m-0 text-sm text-n-slate-11"
        >
          {{
            t('AGENTS.JORNADA.PAGINA.SABE.SITE_DICA', { n: TETO_DE_PAGINAS })
          }}
        </p>
      </form>
    </div>
    <!-- O aviso de mandar (base cheia, arquivo grande, não deu para salvar) fica colado no bloco de mandar e, ao aparecer,
         a gaveta rola até ele: quem tocou numa linha lá embaixo vê o aviso. -->
    <div
      v-if="falhaSalvar || erroArquivo"
      ref="avisoDeMandar"
      data-aviso-de-mandar
      class="flex flex-col gap-3"
    >
      <AgenteErro
        v-if="falhaSalvar"
        data-erro-salvar
        :titulo="t('AGENTS.JORNADA.PAGINA.SABE.ERRO')"
        :garantia="t('AGENTS.JORNADA.PAGINA.SABE.ERRO_GARANTIA')"
        :acao="t('AGENTS.JORNADA.COMUM.TENTAR_DE_NOVO')"
        :carregando="salvando"
        @acao="salvar(falhaSalvar)"
      />
      <AgenteErro
        v-if="erroArquivo"
        data-erro-arquivo
        tom="ambar"
        :titulo="erroArquivo"
      />
    </div>
    <!-- Recebe o foco ao aparecer: é o que o leitor de tela lê, e a pessoa vê onde estava o cartão. -->
    <p
      v-if="avisoDoCartao"
      ref="textoDoAviso"
      data-aviso-do-cartao
      role="status"
      tabindex="-1"
      class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-teal-2 text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
    >
      <span
        :class="avisoDoCartao.icone"
        class="size-4 shrink-0 mt-0.5 text-n-teal-11"
        aria-hidden="true"
      />
      {{ avisoDoCartao.texto }}
    </p>
    <!-- #3675 — quem só vê: quem resolve, em vez de cartões que mandam agir sem botão. -->
    <p
      v-if="quemCuida"
      data-quem-cuida
      class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-alpha-2 text-n-slate-12"
    >
      <span
        class="i-lucide-user-cog size-4 shrink-0 mt-0.5 text-n-slate-11"
        aria-hidden="true"
      />
      {{
        t(
          'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.QUEM_CUIDA',
          { n: quemCuida, agente: nome },
          quemCuida
        )
      }}
    </p>
    <!-- #3672 — a fila aparece onde a página conta, também sem as conferências (agente de cotação): o material que não
         deu para ler e a página do site que não abriu de novo dão o passo do mesmo jeito. -->
    <UmProblemaPorVez
      v-if="problemas.length"
      :problemas="problemas"
      :nome="nome"
      :pode-gerenciar="escreve"
      :pode-contar="podeContar"
      :resolvendo="resolvendo"
      @resolver="resolver"
      @mandar-outro="mandarOutroDoProblema"
      @mandar-novo="mandarNovoDoProblema"
      @mandar-resto="mandarRestoDoProblema"
      @ler-as-que-faltaram="lerAsQueFaltaram"
      @ler-de-novo="lerDeNovoDoProblema"
      @tirar="tirarDoProblema"
      @ja-contei="jaConteiDoProblema"
      @ja-contei-o-resto="pedirJaConteiResto"
      @corrigir="emit('corrigir')"
      @corrigir-endereco="corrigirEnderecoDoProblema"
      @mostrando="cartao = $event"
    />
    <template v-if="conferencias">
      <!-- O aviso da ação que acabou de dar certo vem sozinho: o "Tudo certo" ao lado repetiria (ou contradiria). -->
      <p
        v-if="tudoCerto && !avisoDoCartao"
        data-tudo-certo
        role="status"
        class="flex items-center gap-2 p-3 m-0 text-sm rounded-xl bg-n-teal-2 text-n-slate-12"
      >
        <span
          class="i-lucide-circle-check size-4 text-n-teal-11"
          aria-hidden="true"
        />
        {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.TUDO_CERTO', { nome }) }}
      </p>
      <AgenteErro
        v-if="erroConferencia"
        data-erro-conferencia
        tom="ambar"
        :titulo="erroConferencia"
      />
    </template>

    <input
      ref="seletor"
      data-seletor
      type="file"
      class="hidden"
      @change="aoEscolherArquivo"
    />

    <AgenteErro
      v-if="erroLer"
      data-erro-ler
      :titulo="t('AGENTS.JORNADA.PAGINA.SABE.LER_ERRO')"
      :garantia="t('AGENTS.JORNADA.PAGINA.SABE.ERRO_GARANTIA')"
      :acao="t('AGENTS.JORNADA.COMUM.TENTAR_DE_NOVO')"
      @acao="emit('reler')"
    />
    <ul
      v-else-if="lista.length"
      :aria-label="t('AGENTS.JORNADA.PAGINA.SABE.LISTA')"
      class="flex flex-col gap-2 p-0 m-0 list-none"
    >
      <MaterialLinha
        v-for="fonte in lista"
        :key="fonte.id"
        :fonte="fonte"
        :nome-agente="nome"
        mostrar-original
        :relendo="fonte.id in relendo"
        :estado="estadoDe(fonte)"
        :reler-parado="escreve && paradoAlemDoTeto(fonte)"
        :agora="agora"
        :continuado="comContinuacao.has(fonte.id)"
        :no-cartao="noCartao(fonte)"
        :pode-gerenciar="escreve"
        :pode-contar="podeContar"
        :mantido="somenteLeitura"
        pode-corrigir-endereco
        @ler-de-novo="lerDeNovo"
        @tirar="pedirTirar"
        @ja-contei="pedirJaContei"
        @mandar-outro="escolherArquivo"
        @contar="emit('corrigir')"
        @corrigir-endereco="corrigirEndereco"
        @mandar-novo="escolherArquivo()"
        @usar-so-a-colada="pedirSoAColada"
        @ler-o-site-todo="lerOSiteTodo"
      />
    </ul>
    <div
      v-else-if="!carregandoFontes"
      data-vazio
      class="flex flex-col items-center gap-2 p-6 text-sm text-center rounded-2xl bg-n-slate-2 text-n-slate-11"
    >
      <span class="i-lucide-book-open size-8" aria-hidden="true" />
      <p class="m-0">{{ t('AGENTS.JORNADA.PAGINA.SABE.VAZIO', { nome }) }}</p>
    </div>

    <PerguntasParaConferir
      v-if="escreve && perguntas.length"
      :agent-id="agente.id"
      :nome-agente="nome"
      :perguntas="perguntas"
      @resolvida="emit('perguntaResolvida', $event)"
    />

    <template v-if="escreve" #rodape>
      <!-- #3543 — com o bloco aberto, o rodapé só fecha (e diz isso): "Mandar" mora no próprio bloco. -->
      <AgenteBotao
        data-mandar
        tamanho="lg"
        :variante="adicionando ? 'contorno' : undefined"
        :icone="adicionando ? 'i-lucide-x' : 'i-lucide-plus'"
        :aria-expanded="adicionando ? 'true' : 'false'"
        @click="alternarAdicionar"
      >
        {{
          adicionando
            ? t('AGENTS.JORNADA.COMUM.FECHAR')
            : t('AGENTS.JORNADA.PAGINA.SABE.MANDAR')
        }}
      </AgenteBotao>
    </template>

    <DialogoAcao
      ref="dialogoTirar"
      :titulo="
        t('AGENTS.JORNADA.PAGINA.SABE.TIRAR_TITULO', {
          nome: nomeDaFonte(tirando),
        })
      "
      :texto="
        tirandoJaContei
          ? t(
              tirandoSite
                ? 'AGENTS.JORNADA.PAGINA.SABE.TIRAR_TEXTO_JA_CONTEI'
                : 'AGENTS.JORNADA.PAGINA.SABE.TIRAR_TEXTO_JA_CONTEI_ARQUIVO',
              { agente: nome }
            )
          : t('AGENTS.JORNADA.PAGINA.SABE.TIRAR_TEXTO', { agente: nome })
      "
      :confirmar="
        tirandoJaContei
          ? t(
              tirandoSite
                ? 'AGENTS.JORNADA.PAGINA.SABE.TIRAR_O_SITE'
                : 'AGENTS.JORNADA.PAGINA.SABE.TIRAR_O_ARQUIVO'
            )
          : t('AGENTS.JORNADA.PAGINA.SABE.TIRAR')
      "
      :variante="tirandoJaContei ? 'primario' : 'perigo'"
      :cancelar="
        tirandoJaContei
          ? t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.VOLTAR')
          : undefined
      "
      :erro-titulo="t('AGENTS.JORNADA.PAGINA.SABE.ERRO')"
      :erro-garantia="t('AGENTS.JORNADA.PAGINA.SABE.ERRO_GARANTIA')"
      :executar="tirar"
      @fechada="tirando = null"
    />
    <DialogoAcao
      ref="dialogoSoAColada"
      :titulo="
        t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.SO_A_COLADA_TITULO', {
          titulo: tituloDaColada,
        })
      "
      :texto="
        t(
          'AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.SO_A_COLADA_TEXTO',
          { nome, n: outrasPaginas },
          outrasPaginas
        )
      "
      :confirmar="
        t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.SO_A_COLADA_CONFIRMAR')
      "
      :erro-titulo="t('AGENTS.JORNADA.PAGINA.SABE.ERRO')"
      :erro-garantia="t('AGENTS.JORNADA.PAGINA.SABE.ERRO_GARANTIA')"
      :executar="usarSoAColada"
      @fechada="soAColada = null"
    />
    <DialogoAcao
      ref="dialogoJaConteiResto"
      :titulo="
        t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.CONFIRMAR_TITULO', {
          nome: contandoResto?.nome,
        })
      "
      :texto="
        t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.CONFIRMAR_TEXTO', {
          agente: nome,
        })
      "
      :confirmar="
        t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.CONFIRMAR')
      "
      variante="primario"
      :cancelar="t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.VOLTAR')"
      :erro-titulo="t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.ERRO')"
      :erro-garantia="
        t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.ERRO_GARANTIA', {
          agente: nome,
        })
      "
      :executar="confirmarJaConteiResto"
      @fechada="contandoResto = null"
    />
  </AgenteGaveta>
</template>
