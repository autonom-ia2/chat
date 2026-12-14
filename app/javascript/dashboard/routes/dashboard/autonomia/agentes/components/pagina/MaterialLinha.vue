<script setup>
import { computed, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteMenuMais from '../AgenteMenuMais.vue';
import AgenteBotao from '../AgenteBotao.vue';
import ArquivoOriginal from './ArquivoOriginal.vue';
import { ehSite, estadoDaFonte, nomeDaFonte } from '../../utils/pagina';
import { ehFotoDaBase } from '../../utils/estadoDoMaterial';
import {
  ACAO,
  COBRANCA_DA_OPENAI,
  ROTULO_DA_ACAO,
  rotuloDoJaContei,
  TENTANDO_DE_NOVO,
  avisoDaFonte,
  horaDaNovaLeitura,
  problemaDaFonte,
  tentandoDeNovo,
} from '../../utils/motivoDaFonte';
import {
  CAIU,
  contagemNaLinha,
  estadoDoCaiu,
  nomeDaPagina,
  paginasParaVer,
  podeLerOSiteTodo,
  podeUsarSoAColada,
  siteLido,
} from '../../utils/siteLido';
import { useFusoDaConta } from '../../composables/useFusoDaConta';
import { usePodeColocarCredito } from '../../composables/usePodeColocarCredito';

// #1181 PR3 (protótipo srcRow, T09) — um arquivo ou site do agente: o nome e o estado em palavras
// (Lendo…, Pronto, Não consegui ler), sem nota, confiança nem percentual. Quem gerencia tem o "⋯"
// (Ler de novo, só para site; Tirar) e, no que não deu para ler, "Mandar outro".
// #1503 — a caixa da base na criação reaproveita a linha: o estado vem pronto (`estado`, do material
// da conversa), sem "Ler de novo" (`podeReler`), com o texto do problema dela (`problema`) e a
// confirmação de tirar no slot, dentro da própria linha. Lá o nome quebra em até duas linhas
// (`nomeEmDuasLinhas`): a coluna da criação é estreita; na gaveta da página ele continua numa linha.
const props = defineProps({
  fonte: { type: Object, required: true },
  nomeAgente: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
  // #3579 — material que nós cuidamos (o oficial do contratado): o aviso diz quem cuida, sem pedir arquivo.
  mantido: { type: Boolean, default: false },
  // The agent drawer uses the agent endpoint; post material belongs to a different API.
  mostrarOriginal: { type: Boolean, default: false },
  // #1369 — "Ler de novo" pedido e o site ainda não voltou da leitura: mostra "Lendo…".
  relendo: { type: Boolean, default: false },
  // Estado já decidido por quem usa ('lendo' | 'pronto' | 'falha'); vazio = lido da fonte.
  // #1426 — na Fase 2 a gaveta manda o estado real (utils/estadoDoMaterial): também 'revisando' (lido, mas a revisão
  // não terminou: ainda não é Pronto) e 'atencao' ("Precisa de você": a revisão não aprovou e o agente não o usa).
  estado: { type: String, default: '' },
  podeReler: { type: Boolean, default: true },
  // Texto no lugar de "{nome} ainda não usa este…" (ex.: arquivo grande demais).
  problema: { type: String, default: '' },
  nomeEmDuasLinhas: { type: Boolean, default: false },
  // #1426 — arquivo ou foto parado em "Lendo…" ou "Revisando…" além do teto da releitura (o worker caiu): libera
  // "Ler de novo".
  relerParado: { type: Boolean, default: false },
  // #3532 — onde quem usa sabe levar à conversa ("Contar na conversa": o campo da conversa na criação, "Mudar {nome}" na
  // página) e ao campo do site preenchido ("Corrigir o endereço"). Sem eles, o caminho é o arquivo.
  podeContar: { type: Boolean, default: false },
  podeCorrigirEndereco: { type: Boolean, default: false },
  // #3543 — o relógio de quem usa (ms), para a página que não abriu passar de "vou tentar às 15:40" a "tentando" e, sem
  // notícia no prazo, às saídas, com a gaveta aberta. Sem ele, a hora de agora.
  agora: { type: Number, default: null },
  // #3543 — a continuação deste site ("Ler as que faltaram") já está na lista: a linha conta só as lidas.
  continuado: { type: Boolean, default: false },
  // #3675 — o passo deste material que o cartão "um problema por vez" logo acima mostra: a linha fica com o nome e o
  // estado, e diz que o passo está no cartão (o mesmo texto e os mesmos botões, duas vezes, confundiam). `motivo`: a
  // leitura que não serviu; `caiu`: a página do site que não abriu. Só esse passo sai da linha.
  noCartao: {
    type: String,
    default: '',
    validator: v => ['', 'motivo', 'caiu'].includes(v),
  },
});

const emit = defineEmits([
  'lerDeNovo',
  'tirar',
  // #3675 — "Já contei, pode tirar este site": quem usa confirma, com um texto que diz que nada se perde.
  'jaContei',
  'mandarOutro',
  'contar',
  'corrigirEndereco',
  // O aviso do "Pronto" (fala pouco de preço…): mandar um arquivo A MAIS, sem tirar o material bom.
  'mandarNovo',
  // #3543 — site lido inteiro: ficar só com a página colada (quem usa confirma antes) e voltar ao site todo.
  'usarSoAColada',
  'lerOSiteTodo',
]);

const { t, locale } = useI18n();
const fuso = useFusoDaConta();
const podeColocarCredito = usePodeColocarCredito();

const estado = computed(() => {
  if (props.relendo) return 'lendo';
  return props.estado || estadoDaFonte(props.fonte);
});
const site = computed(() => ehSite(props.fonte));
const foto = computed(() => ehFotoDaBase(props.fonte));
const icone = computed(() => {
  if (site.value) return 'i-lucide-globe';
  return foto.value ? 'i-lucide-image' : 'i-lucide-file-text';
});
// #1427 — PDF escaneado sendo lido por OCR: "Lendo a página X de N…" (N = as páginas que vão ser lidas). O servidor só
// manda o progresso enquanto lê, e só na Fase 2; #3540, também o PDF com texto selecionável, a cada 25 páginas. Parado além do teto da
// releitura (o worker caiu), vale "Lendo…" com "Ler de novo": a página anotada já não diz nada.
const progresso = computed(() => {
  const { pagina, total } = props.fonte.metadata?.progresso || {};
  const lendo =
    estado.value === 'lendo' && !props.relendo && !props.relerParado;
  return lendo && pagina && total ? { pagina, total } : null;
});
// #3543 — no site, a contagem de páginas: "Lendo… 3 de 20 páginas" (20 = as que vão ser lidas, nunca o total do site).
const textoDoProgresso = computed(() =>
  siteLido(props.fonte)
    ? t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.LENDO_PAGINAS', progresso.value)
    : t('AGENTS.JORNADA.PAGINA.SABE.LENDO_PAGINA', progresso.value)
);
const girando = computed(() => ['lendo', 'revisando'].includes(estado.value));
const amarelo = computed(() => ['falha', 'atencao'].includes(estado.value));
const ICONE_DO_ESTADO = {
  pronto: 'i-lucide-check',
  atencao: 'i-lucide-hand',
  falha: 'i-lucide-triangle-alert',
};
const idioma = computed(() => String(locale.value).replace('_', '-'));
// #3543 — o site lido inteiro (utils/siteLido.js): o nome é o domínio, a linha de status conta as páginas ("Pronto · 20
// de 34 páginas", um formato só),
// "Ver as 12 páginas" abre os títulos, e a página que não abriu fica no relógio da linha, não num cartão: quem tenta de
// novo é o sistema (o cartão só vem quando o servidor diz que a nova tentativa também falhou). Site de antes do #3543
// (sem `metadata.site`) segue como era.
const lido = computed(() => siteLido(props.fonte));
const siteProntoNaLinha = computed(
  () => Boolean(lido.value) && estado.value === 'pronto'
);
const contagem = computed(() => contagemNaLinha(lido.value));
// #3543 (diretor de arte, B4) — a contagem do site ("Pronto · 20 de 34 páginas", "Lendo… 3 de 20 páginas") em text-sm;
// a linha de status dos outros materiais fica como está.
const contagemDoSite = computed(
  () =>
    Boolean(lido.value) &&
    ((estado.value === 'pronto' && Boolean(contagem.value)) ||
      Boolean(progresso.value))
);
const paginasNaLinha = computed(() => {
  if (!contagem.value) return '';
  return lido.value.total > contagem.value && !props.continuado
    ? t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.CAIU_CONTAGEM', {
        lidas: contagem.value,
        total: lido.value.total,
      })
    : t(
        'AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.PAGINAS',
        { n: contagem.value },
        contagem.value
      );
});
const nome = computed(() => {
  // O endereço que não existe aparece inteiro (nomeInteiro): o erro costuma estar no caminho, não no domínio.
  if (props.fonte.motivo === 'site_nao_existe') {
    return props.fonte.reference || nomeDaFonte(props.fonte);
  }
  if (lido.value?.continuaDe && lido.value.lidas.length) {
    const n = lido.value.lidas.length;
    return t(
      'AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.NOME_CONTINUACAO',
      { dominio: lido.value.dominio, n },
      n
    );
  }
  return nomeDaFonte(props.fonte);
});
// "Ver as 12 páginas": só os títulos das lidas, sem endereço.
const listaId = `paginas-${useId()}`;
const paginasAbertas = ref(false);
const paraVer = computed(() => paginasParaVer(lido.value));
const titulos = computed(() => (lido.value?.lidas || []).map(nomeDaPagina));
const tituloDaColada = computed(() => titulos.value[0] || '');
// Página que não abriu: a linha diz "11 de 12 páginas" com o relógio, e embaixo, na largura toda, "Uma página não abriu.
// Vou tentar de novo sozinho às 15:40." Passada a hora sem notícia do servidor, "Estou tentando de novo." (a tela não
// decide sozinha que falhou). Se a nova tentativa falhou, o cartão da gaveta traz as saídas.
// Sem o relógio de quem usa (`agora`), a linha com página que não abriu anda no próprio, a cada 30 s.
const RELOGIO_DA_LINHA_MS = 30000;
const relogioDaLinha = ref(Date.now());
let relogioLocal = null;
watch(
  () => props.agora === null && Boolean(lido.value?.caiu.length),
  precisa => {
    clearInterval(relogioLocal);
    relogioLocal = precisa
      ? setInterval(() => {
          relogioDaLinha.value = Date.now();
        }, RELOGIO_DA_LINHA_MS)
      : null;
  },
  { immediate: true }
);
onBeforeUnmount(() => clearInterval(relogioLocal));
const caiu = computed(() =>
  siteProntoNaLinha.value
    ? estadoDoCaiu(lido.value, props.agora ?? relogioDaLinha.value)
    : ''
);
// A nova tentativa também falhou: as que não abriram entram no fim de "Ver as N páginas", com o alerta, e contam no N
// (com uma página lida só, é por elas que a lista aparece).
const caidasNaLista = computed(() =>
  caiu.value === CAIU.DESISTIU ? lido.value.caiu.map(nomeDaPagina) : []
);
const paginasDoVer = computed(() =>
  caidasNaLista.value.length
    ? lido.value.lidas.length + caidasNaLista.value.length
    : paraVer.value
);
const contagemDoCaiu = computed(() =>
  t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.CAIU_CONTAGEM', {
    lidas: lido.value.lidas.length,
    total: lido.value.total,
  })
);
const TEXTO_DO_CAIU = {
  [CAIU.AGENDADO]: d =>
    t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.CAIU_AGENDADO', d, d.caiu),
  [CAIU.TENTANDO]: d =>
    t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.CAIU_TENTANDO', d, d.caiu),
  [CAIU.DESISTIU]: d =>
    t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.CAIU', d, d.caiu),
};
// #3543 — a nova tentativa também falhou: a linha mostra as saídas ali mesmo (as do cartão da gaveta), para não depender
// do menu "…".
const acoesDoCaiu = computed(() =>
  caiu.value === CAIU.DESISTIU && props.podeGerenciar
    ? [
        ...(props.podeContar ? [ACAO.CONTAR] : []),
        ...(props.podeReler ? [ACAO.LER] : []),
      ]
    : []
);
const textoDoCaiu = computed(() =>
  TEXTO_DO_CAIU[caiu.value]({
    caiu: lido.value.caiu.length,
    // "Bia já usa as outras 4" ou, com só a colada lida, "Bia já usa a página que você colou".
    usa: t(
      'AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.JA_USA',
      { nome: props.nomeAgente, lidas: lido.value.lidas.length },
      lido.value.lidas.length
    ),
    pagina: nomeDaPagina(lido.value.caiu[0]),
    hora: horaDaNovaLeitura(
      { nova_leitura_em: lido.value.novaTentativaEm },
      { fuso: fuso.value, idioma: idioma.value }
    ),
  })
);
// Uma página só, sem dizer por quê (nem "só achei esta", nem "só a colada"): ao menos a contagem.
const umaPagina = computed(
  () =>
    lido.value?.lidas.length === 1 &&
    !lido.value.soAcheiEsta &&
    !lido.value.soAColada &&
    !caiu.value
);
// #3665 — os endereços do site que abriram sem o que ler (não existem, não são página, mandam para outro lugar ou não
// têm texto) não contam nas páginas, mas a linha diz quantos são: ninguém fica com "Pronto · 1 página" sem saber das
// outras que o "Lendo… 7 de 12" contou.
const naoLidas = computed(() =>
  siteProntoNaLinha.value ? lido.value.naoLidas.length : 0
);
// O que vai embaixo do nome do site pronto: a página que não abriu, "Ver as 12 páginas", "Só a página “Planos”", "só
// achei esta" ou "1 página", e os endereços sem o que ler.
const detalheDoSite = computed(
  () =>
    siteProntoNaLinha.value &&
    Boolean(
      caiu.value ||
        paginasDoVer.value ||
        lido.value.soAColada ||
        lido.value.soAcheiEsta ||
        umaPagina.value ||
        naoLidas.value
    )
);

// #3532 — o motivo que o servidor manda (Material::Motivo) diz o que houve e o passo, com as ações que existem aqui.
// Sem motivo conhecido (material de antes, problema da própria criação), fica o texto de antes.
const motivo = computed(() =>
  amarelo.value
    ? problemaDaFonte(props.fonte, {
        podeContar: props.podeContar,
        podeCorrigirEndereco: props.podeCorrigirEndereco,
        podeReler: props.podeReler,
        podeColocarCredito: podeColocarCredito.value,
        // O mesmo relógio da página: passada a hora da nova leitura, a linha deixa de esperar quando a página conta.
        agora: new Date(props.agora ?? Date.now()),
      })
    : null
);
const aviso = computed(() =>
  estado.value === 'pronto'
    ? avisoDaFonte(props.fonte, {
        podeContar: props.podeContar,
        mantido: props.mantido,
      })
    : null
);
// #3675 — amarelo é "precisa de você", o mesmo que a página conta (utils/oQuePrecisaDeVoce.js): a nova leitura marcada
// (o sistema ainda está tentando) fica neutra, e o site cuja página não abriu nem na nova tentativa fica amarelo.
const fundoAmarelo = computed(
  () =>
    (amarelo.value && !motivo.value?.agendado) || caiu.value === CAIU.DESISTIU
);
// O que o cartão acima já mostra (o texto e os botões do passo) sai da linha.
const caiuNoCartao = computed(
  () => props.noCartao === 'caiu' && Boolean(caiu.value)
);
const motivoNoCartao = computed(
  () => props.noCartao === 'motivo' && amarelo.value
);
const passoNoCartao = computed(
  () => caiuNoCartao.value || motivoNoCartao.value
);
const textoDoMotivo = computed(() =>
  t(motivo.value.texto, {
    nome: props.nomeAgente,
    hora: horaDaNovaLeitura(props.fonte, {
      fuso: fuso.value,
      idioma: idioma.value,
    }),
  })
);
const textoDoAviso = computed(() =>
  t(aviso.value.texto, {
    nome: props.nomeAgente,
    itens: new Intl.ListFormat(idioma.value, { type: 'conjunction' }).format(
      aviso.value.itens.map(item => t(item))
    ),
  })
);
// O endereço que não existe aparece inteiro: é nele que a pessoa acha o erro. A continuação também (#3543): cortado, o
// "· mais 14 páginas" some no celular.
const nomeInteiro = computed(
  () =>
    props.nomeEmDuasLinhas ||
    props.fonte.motivo === 'site_nao_existe' ||
    Boolean(lido.value?.continuaDe)
);
const AO_AGIR = {
  [ACAO.CONTAR]: () => emit('contar', props.fonte),
  [ACAO.ARQUIVO]: () => emit('mandarOutro', props.fonte),
  [ACAO.FOTO]: () => emit('mandarOutro', props.fonte),
  [ACAO.ENDERECO]: () => emit('corrigirEndereco', props.fonte),
  [ACAO.LER]: () => emit('lerDeNovo', props.fonte),
  [ACAO.CREDITO]: () =>
    window.open(COBRANCA_DA_OPENAI, '_blank', 'noopener,noreferrer'),
};
const agir = acao => AO_AGIR[acao]();
const agirNoAviso = acao => {
  if (acao === ACAO.CONTAR) emit('contar', props.fonte);
  else emit('mandarNovo');
};
// #1426 — o que aparece embaixo da linha amarela: o motivo da revisão (curto e em linguagem simples, escrito pelo
// Revisor) ou, sem ele, o texto padrão; o cartão "um problema por vez" vem no PR 2.
const textoDoProblema = computed(() => {
  if (estado.value === 'atencao') {
    return (
      props.fonte.review?.reason ||
      t('AGENTS.JORNADA.PAGINA.SABE.ATENCAO_TEXTO', { nome: props.nomeAgente })
    );
  }
  return (
    props.problema ||
    t('AGENTS.JORNADA.PAGINA.SABE.FALHA_TEXTO', { nome: props.nomeAgente })
  );
});

const opcoesDoSite = computed(() => {
  if (!siteProntoNaLinha.value || !props.podeReler) return [];
  if (podeUsarSoAColada(lido.value)) {
    return [
      {
        chave: 'so-a-colada',
        texto: t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.USAR_SO_A_COLADA'),
      },
    ];
  }
  return podeLerOSiteTodo(lido.value)
    ? [
        {
          chave: 'site-todo',
          texto: t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.LER_O_SITE_TODO'),
        },
      ]
    : [];
});

const itens = computed(() => [
  ...((site.value && props.podeReler) || props.relerParado
    ? [
        {
          chave: 'ler',
          // #3543 — com "Usar só a página que colei", ler de novo é ler só ela.
          texto: lido.value?.soAColada
            ? t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.LER_ESTA_DE_NOVO')
            : t('AGENTS.JORNADA.PAGINA.SABE.LER_DE_NOVO'),
        },
      ]
    : []),
  ...opcoesDoSite.value,
  {
    chave: 'tirar',
    texto: t('AGENTS.JORNADA.PAGINA.SABE.TIRAR'),
    perigo: true,
  },
]);

const AO_ESCOLHER = {
  ler: () => emit('lerDeNovo', props.fonte),
  'so-a-colada': () => emit('usarSoAColada', props.fonte),
  'site-todo': () => emit('lerOSiteTodo', props.fonte),
  tirar: () => emit('tirar', props.fonte),
};
const escolher = chave => AO_ESCOLHER[chave]();
</script>

<template>
  <li
    data-fonte
    :data-estado="estado"
    class="flex flex-col gap-2 p-3 rounded-xl ring-1 ring-inset"
    :data-no-cartao="passoNoCartao ? '' : undefined"
    :class="
      fundoAmarelo ? 'bg-n-amber-2 ring-n-amber-6' : 'bg-n-solid-1 ring-n-weak'
    "
  >
    <div class="flex items-center gap-3">
      <span
        aria-hidden="true"
        class="grid rounded-lg place-items-center size-10 shrink-0 bg-n-slate-3 text-n-slate-11"
      >
        <span :class="icone" class="size-5" />
      </span>
      <span class="flex flex-col min-w-0 grow">
        <span
          class="text-sm font-medium text-n-slate-12"
          :class="
            nomeInteiro ? 'line-clamp-2 [overflow-wrap:anywhere]' : 'truncate'
          "
          :title="nome"
        >
          {{ nome }}
        </span>
        <!-- #1369 — o estado é anunciado quando muda (Lendo…, Pronto); o aria-busy fica no "⋯", fora
             da região viva, para não segurar o anúncio. -->
        <span
          v-if="!motivo && caiu"
          data-estado-texto
          data-caiu
          role="status"
          aria-live="polite"
          class="inline-flex items-center gap-1 text-sm text-n-slate-11"
        >
          <span
            aria-hidden="true"
            class="size-3.5 shrink-0 text-n-amber-11"
            :class="
              caiu === 'desistiu' ? 'i-lucide-triangle-alert' : 'i-lucide-clock'
            "
          />
          {{ contagemDoCaiu }}
        </span>
        <span
          v-else-if="!motivo"
          data-estado-texto
          role="status"
          aria-live="polite"
          class="inline-flex items-center gap-1"
          :class="{
            'text-sm': contagemDoSite,
            'text-xs': !contagemDoSite,
            'text-n-slate-11': girando,
            'text-n-teal-11': estado === 'pronto',
            'text-n-amber-11': amarelo,
          }"
        >
          <span
            v-if="girando"
            aria-hidden="true"
            class="border-2 rounded-full size-3.5 border-n-slate-7 border-t-n-blue-11 motion-safe:animate-spin"
          />
          <span
            v-else
            aria-hidden="true"
            class="size-3.5"
            :class="ICONE_DO_ESTADO[estado]"
          />
          <template v-if="progresso">
            {{ textoDoProgresso }}
          </template>
          <template v-else-if="estado === 'lendo' && tentandoDeNovo(fonte)">
            {{ t(TENTANDO_DE_NOVO) }}
          </template>
          <template v-else-if="estado === 'lendo'">
            {{
              foto
                ? t('AGENTS.JORNADA.PAGINA.SABE.LENDO_FOTO')
                : t('AGENTS.JORNADA.PAGINA.SABE.LENDO')
            }}
          </template>
          <template v-else-if="estado === 'revisando'">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.REVISANDO') }}
          </template>
          <template v-else-if="estado === 'atencao'">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.ATENCAO') }}
          </template>
          <template v-else-if="estado === 'pronto' && paginasNaLinha">
            {{
              t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.PRONTO_COM_PAGINAS', {
                paginas: paginasNaLinha,
              })
            }}
          </template>
          <template v-else-if="estado === 'pronto'">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.PRONTO') }}
          </template>
          <template v-else>
            {{
              site
                ? t('AGENTS.JORNADA.PAGINA.SABE.FALHA_SITE')
                : t('AGENTS.JORNADA.PAGINA.SABE.FALHA_ARQUIVO')
            }}
          </template>
        </span>
      </span>
      <ArquivoOriginal
        v-if="mostrarOriginal && fonte.file_attached"
        :fonte="fonte"
      />
      <AgenteMenuMais
        v-if="podeGerenciar"
        :rotulo="t('AGENTS.JORNADA.PAGINA.SABE.MAIS_DE', { nome })"
        :itens="itens"
        :aria-busy="relendo ? 'true' : undefined"
        @escolher="escolher"
      />
    </div>
    <div
      v-if="detalheDoSite"
      data-site-lido
      class="flex flex-col items-start gap-1 ps-[3.25rem]"
    >
      <p
        v-if="caiu && !caiuNoCartao"
        data-caiu-texto
        :data-caiu="caiu"
        class="m-0 text-sm text-n-slate-12"
      >
        {{ textoDoCaiu }}
      </p>
      <div
        v-if="acoesDoCaiu.length && !caiuNoCartao"
        data-acoes-do-caiu
        class="flex flex-wrap items-center gap-x-4 gap-y-1"
      >
        <AgenteBotao
          v-for="(acao, posicao) in acoesDoCaiu"
          :key="acao"
          :data-acao="acao"
          :variante="posicao === 0 ? 'contorno' : 'fantasma'"
          :class="{ '-ms-4': posicao > 0 }"
          :icone="acao === ACAO.LER ? 'i-lucide-rotate-cw' : ''"
          @click="agir(acao)"
        >
          {{ t(ROTULO_DA_ACAO[acao]) }}
        </AgenteBotao>
      </div>
      <template v-if="paginasDoVer">
        <button
          type="button"
          data-ver-paginas
          :aria-expanded="paginasAbertas ? 'true' : 'false'"
          :aria-controls="listaId"
          class="inline-flex items-center gap-1 px-1 -ms-1 text-sm font-semibold rounded-lg min-h-11 text-n-blue-11 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="paginasAbertas = !paginasAbertas"
        >
          <span
            aria-hidden="true"
            class="size-4 transition-transform i-lucide-chevron-down motion-reduce:transition-none"
            :class="{ 'rotate-180': paginasAbertas }"
          />
          {{
            t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.VER', { n: paginasDoVer })
          }}
        </button>
        <ul
          v-show="paginasAbertas"
          :id="listaId"
          data-paginas
          :aria-label="
            t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.LISTA', {
              nome: nomeAgente,
            })
          "
          class="flex flex-col w-full min-w-0 gap-1 p-0 pb-1 m-0 list-none"
        >
          <li
            v-for="(titulo, i) in titulos"
            :key="i"
            class="flex items-start min-w-0 gap-2 text-sm text-n-slate-12"
          >
            <span
              aria-hidden="true"
              class="i-lucide-file-text size-4 shrink-0 mt-0.5 text-n-slate-11"
            />
            <span class="min-w-0 truncate">{{ titulo }}</span>
          </li>
          <li
            v-for="(titulo, i) in caidasNaLista"
            :key="`caiu-${i}`"
            data-pagina-caiu
            class="relative flex items-start min-w-0 gap-2 text-sm text-n-slate-12"
          >
            <span
              aria-hidden="true"
              class="i-lucide-triangle-alert size-4 shrink-0 mt-0.5 text-n-amber-11"
            />
            <span class="min-w-0 truncate">{{ titulo }}</span>
            <span class="sr-only">
              {{ t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.NAO_ABRIU') }}
            </span>
          </li>
        </ul>
      </template>
      <p
        v-else-if="lido.soAColada"
        data-so-a-colada
        class="w-full min-w-0 m-0 text-sm truncate text-n-slate-11"
      >
        {{
          t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.SO_A_COLADA', {
            titulo: tituloDaColada,
          })
        }}
      </p>
      <p
        v-else-if="lido.soAcheiEsta"
        data-uma-so
        class="m-0 text-sm text-n-slate-11"
      >
        {{ t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.UMA_SO') }}
      </p>
      <p
        v-else-if="umaPagina"
        data-uma-pagina
        class="m-0 text-sm text-n-slate-11"
      >
        {{ t('AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.UMA') }}
      </p>
      <p v-if="naoLidas" data-nao-lidas class="m-0 text-sm text-n-slate-11">
        {{
          t(
            'AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.NAO_LIDAS',
            { n: naoLidas },
            naoLidas
          )
        }}
      </p>
    </div>
    <div v-if="motivo" class="flex flex-col items-start gap-1">
      <p
        data-estado-texto
        role="status"
        aria-live="polite"
        class="flex items-start gap-2 m-0 text-sm font-semibold text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="size-4 shrink-0 mt-0.5 text-n-amber-11"
          :class="
            motivo.agendado ? 'i-lucide-clock' : 'i-lucide-triangle-alert'
          "
        />
        {{ t(motivo.titulo) }}
      </p>
      <p
        v-if="!motivoNoCartao"
        data-problema
        class="m-0 text-sm text-n-slate-12 ps-6"
      >
        {{ textoDoMotivo }}
      </p>
      <div
        v-if="
          !motivoNoCartao &&
          podeGerenciar &&
          (motivo.acoes.length || motivo.jaContei)
        "
        class="flex flex-wrap items-center mt-1 gap-x-4 gap-y-1 ps-6"
      >
        <AgenteBotao
          v-for="(acao, posicao) in motivo.acoes"
          :key="acao"
          :data-acao="acao"
          :variante="
            posicao === 0 && !motivo.agendado ? 'contorno' : 'fantasma'
          "
          :class="{ '-ms-4': posicao > 0 || motivo.agendado }"
          :icone="acao === 'ler' ? 'i-lucide-rotate-cw' : ''"
          @click="agir(acao)"
        >
          {{ t(ROTULO_DA_ACAO[acao]) }}
        </AgenteBotao>
        <!-- #3675 — depois de contar na conversa, o site que não deixa ler sai por aqui (quem usa confirma antes). -->
        <AgenteBotao
          v-if="motivo.jaContei"
          :data-acao="ACAO.JA_CONTEI"
          variante="fantasma"
          class="-ms-4"
          icone="i-lucide-trash-2"
          @click="emit('jaContei', fonte)"
        >
          {{ t(rotuloDoJaContei(fonte)) }}
        </AgenteBotao>
      </div>
    </div>
    <div
      v-else-if="amarelo && !motivoNoCartao"
      class="flex flex-col items-start gap-2"
    >
      <p data-problema class="m-0 text-sm text-n-slate-12">
        {{ textoDoProblema }}
      </p>
      <AgenteBotao
        v-if="podeGerenciar"
        data-mandar-outro
        variante="contorno"
        @click="emit('mandarOutro', fonte)"
      >
        {{ t('AGENTS.JORNADA.PAGINA.SABE.MANDAR_OUTRO') }}
      </AgenteBotao>
    </div>
    <div
      v-else-if="aviso"
      data-aviso
      class="flex flex-col items-start gap-1 px-3 py-2 rounded-lg bg-n-amber-2"
    >
      <p class="flex gap-2 m-0 text-sm text-n-slate-12">
        <span
          aria-hidden="true"
          class="i-lucide-lightbulb size-4 shrink-0 mt-0.5 text-n-amber-11"
        />
        {{ textoDoAviso }}
      </p>
      <AgenteBotao
        v-if="podeGerenciar && aviso.acao"
        class="ms-4"
        variante="fantasma"
        :data-acao="aviso.acao"
        @click="agirNoAviso(aviso.acao)"
      >
        {{ t(ROTULO_DA_ACAO[aviso.acao]) }}
      </AgenteBotao>
    </div>
    <p
      v-if="passoNoCartao"
      data-passo-no-cartao
      class="flex items-center gap-2 m-0 text-sm text-n-slate-11 ps-[3.25rem]"
    >
      <span class="i-lucide-arrow-up size-4 shrink-0" aria-hidden="true" />
      {{ t('AGENTS.JORNADA.PAGINA.SABE.NO_CARTAO') }}
    </p>
    <slot />
  </li>
</template>
