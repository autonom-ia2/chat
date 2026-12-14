<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../AgenteBotao.vue';
import EscolhaRadio from '../EscolhaRadio.vue';
import { deForaNoCartao, nomeDaPagina } from '../../utils/siteLido';
import { ehSite, nomeDaFonte } from '../../utils/pagina';
import {
  ESTADO_MATERIAL,
  ehFotoDaBase,
  estadoDoMaterial,
} from '../../utils/estadoDoMaterial';
import {
  ACAO,
  COBRANCA_DA_OPENAI,
  ROTULO_DA_ACAO,
  rotuloDoJaContei,
  problemaDaFonte,
} from '../../utils/motivoDaFonte';
import { usePodeColocarCredito } from '../../composables/usePodeColocarCredito';

// #1426 (tema 4b) — "um problema por vez" (mockup aprovado em 19/10): o que as conferências acharam no
// material, um cartão de cada vez, com "1 de N", uma explicação simples e no máximo duas saídas. Nada trava: "Pular por
// agora" passa para o próximo, e o agente segue atendendo com o resto do material. Nada se resolve sozinho: cada saída é
// a pessoa que escolhe. Quem só vê lê o cartão, sem as ações. "Ficar só com X" (duplicado) tira o repetido pelo
// mesmo caminho do "Tirar" da gaveta, com a mesma confirmação.
// Tipos (Material::Problemas): vazio, ocr (leitura ruim), sem_cabecalho (tabela sem títulos), duplicado, contradicao e
// paginas_de_fora (o material vale com o que foi lido).
// #3543 — páginas de fora de um site lido inteiro: a gaveta põe o site no problema (`site`, de utils/siteLido.js). O
// cartão diz quantas li, nomeia as que ficaram de fora (até 5 e "e mais N") e a saída é o sistema ler o resto sozinho
// ("Ler as que faltaram"), nunca pedir um endereço que a pessoa não conhece. O teto de tamanho também é "li X de N".
// `site_caiu` (montado pela gaveta quando o servidor diz que a nova tentativa também falhou): a página que não abriu de
// novo, com "Contar na conversa" e "Ler de novo". Antes disso, a página que caiu fica só no relógio da linha.
// #3672 — `material` (montado por utils/oQuePrecisaDeVoce.js): o material que precisa da pessoa e não tem cartão próprio
// (não deu para ler, a revisão não aprovou). O cartão diz qual é, o motivo e as ações da linha (utils/motivoDaFonte.js),
// para o "1 de N" ser o mesmo N que a página conta.
const props = defineProps({
  problemas: { type: Array, required: true },
  nome: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
  // #3672 — onde "Contar na conversa" leva a algum lugar (o mesmo da linha do material).
  podeContar: { type: Boolean, default: false },
  // O problema que está sendo resolvido (o botão mostra que está salvando).
  resolvendo: { type: String, default: '' },
});

const emit = defineEmits([
  'resolver',
  'mandarOutro',
  'mandarNovo',
  'mandarResto',
  'lerAsQueFaltaram',
  'lerDeNovo',
  'tirar',
  // #3675 — "Já contei, pode tirar este site": quem mostra confirma com um texto próprio (nada se perde).
  'jaContei',
  'jaConteiOResto',
  'corrigir',
  'corrigirEndereco',
  // #3675 — o cartão que está na tela (tipo e materiais): a linha deles, na lista abaixo, não repete o passo.
  'mostrando',
]);

const { t, locale } = useI18n();

const escolha = ref(null);
// "Pular por agora" (sempre presente): o cartão pulado sai da fila até a gaveta abrir de novo. Pulado o último, o
// cartão some; o que precisa da pessoa continua contado no quadro "O que sabe" da página.
const pulados = ref([]);
const fila = computed(() =>
  props.problemas.filter(problema => !pulados.value.includes(problema.id))
);
const atual = computed(() => fila.value[0]);
watch(
  () => atual.value?.id,
  () => {
    escolha.value = null;
    emit('mostrando', {
      tipo: atual.value?.tipo || '',
      fontes: atual.value?.fontes || [],
    });
  },
  { immediate: true }
);

const pular = () => {
  pulados.value = [...pulados.value, atual.value.id];
};

// Chaves estáticas (a trava de lint da CI recusa chave montada em tempo de execução).
const CHAVES = {
  vazio: 'VAZIO',
  ocr: 'OCR',
  sem_cabecalho: 'SEM_CABECALHO',
  duplicado: 'DUPLICADO',
  contradicao: 'CONTRADICAO',
  paginas_de_fora: 'PAGINAS',
};
const chave = computed(() => CHAVES[atual.value?.tipo] || 'VAZIO');

const MOTIVOS = {
  falha: () =>
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.MOTIVO.FALHA'),
  grande: () =>
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.MOTIVO.GRANDE'),
  limite: () =>
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.MOTIVO.LIMITE'),
  tempo: () =>
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.MOTIVO.TEMPO'),
};
// Os motivos das páginas de fora, em palavras, juntos como a língua junta ("a, b e c").
const motivos = computed(() => {
  const lista = (atual.value?.motivos || [])
    .map(motivo => MOTIVOS[motivo]?.())
    .filter(Boolean);
  if (!lista.length)
    return t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.MOTIVO.LIMITE');
  // O idioma do painel vem como "pt_BR"; o Intl quer "pt-BR".
  const idioma = String(locale.value).replaceAll('_', '-');
  return new Intl.ListFormat(idioma, { type: 'conjunction' }).format(lista);
});
const dados = computed(() => ({
  ...atual.value,
  agente: props.nome,
  motivos: motivos.value,
  proximo: (atual.value?.lidas || 0) + 1,
}));

// Variantes do texto: a leitura ruim de um arquivo (não foto), as páginas de fora sem o total conhecido e, #3540, o
// arquivo lido até o teto em outra unidade (`slides` do PowerPoint, `parte` do Word, que não tem página no arquivo).
const SUFIXO_DA_UNIDADE = { slides: '_SLIDES', parte: '_PARTE' };
const sufixo = computed(() => {
  if (atual.value?.tipo === 'ocr' && !atual.value.foto) return '_ARQUIVO';
  if (atual.value?.tipo !== 'paginas_de_fora') return '';
  const daUnidade = SUFIXO_DA_UNIDADE[atual.value.unidade];
  if (daUnidade) return daUnidade;
  return atual.value.total ? '' : '_SEM_TOTAL';
});
const TEXTOS = {
  VAZIO: {
    titulo: d => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.VAZIO.TITULO', d),
    texto: d => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.VAZIO.TEXTO', d),
  },
  OCR: {
    titulo: d => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.OCR.TITULO', d),
    texto: d => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.OCR.TEXTO', d),
  },
  OCR_ARQUIVO: {
    titulo: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.OCR.TITULO_ARQUIVO', d),
    texto: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.OCR.TEXTO_ARQUIVO', d),
  },
  SEM_CABECALHO: {
    titulo: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SEM_CABECALHO.TITULO', d),
    texto: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SEM_CABECALHO.TEXTO', d),
  },
  DUPLICADO: {
    titulo: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.DUPLICADO.TITULO', d),
    texto: d => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.DUPLICADO.TEXTO', d),
  },
  CONTRADICAO: {
    titulo: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.CONTRADICAO.TITULO', d),
    texto: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.CONTRADICAO.TEXTO', d),
  },
  PAGINAS: {
    titulo: d => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.TITULO', d),
    texto: d => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.TEXTO', d),
  },
  PAGINAS_SEM_TOTAL: {
    titulo: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.TITULO_SEM_TOTAL', d),
    texto: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.TEXTO_SEM_TOTAL', d),
  },
  PAGINAS_SLIDES: {
    titulo: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.TITULO_SLIDES', d),
    texto: d =>
      t(
        'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.TEXTO_SLIDES',
        d,
        d.lidas
      ),
  },
  PAGINAS_PARTE: {
    titulo: d =>
      t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.TITULO_PARTE', d),
    // O último trecho lido ("Parei em …") diz até onde foi; sem ele (nada de texto antes do corte), "o começo".
    texto: d =>
      d.ate
        ? t(
            'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.TEXTO_PARTE_ATE',
            d
          )
        : t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.TEXTO_PARTE', d),
  },
};
// #3672 — o cartão do material: o motivo e as ações da linha, na gaveta (onde se relê e se corrige o endereço).
const podeColocarCredito = usePodeColocarCredito();
const material = computed(() =>
  atual.value?.tipo === 'material' ? atual.value.fonte : null
);
const iconeDoMaterial = computed(() => {
  if (ehSite(material.value)) return 'i-lucide-globe';
  return ehFotoDaBase(material.value) ? 'i-lucide-image' : 'i-lucide-file-text';
});
const nomeDoMaterial = computed(() =>
  material.value?.motivo === 'site_nao_existe'
    ? material.value.reference || nomeDaFonte(material.value)
    : nomeDaFonte(material.value)
);
const motivoDoMaterial = computed(
  () =>
    material.value &&
    problemaDaFonte(material.value, {
      podeContar: props.podeContar,
      podeCorrigirEndereco: true,
      podeReler: true,
      podeColocarCredito: podeColocarCredito.value,
    })
);
const atencao = computed(
  () => estadoDoMaterial(material.value) === ESTADO_MATERIAL.ATENCAO
);
// Sem motivo conhecido (material de antes do #3532): o texto de sempre da linha, com as duas saídas que ele cita
// ("Mandar arquivo" e, onde há conversa, "Contar na conversa").
const tituloDoMaterial = computed(() => {
  if (motivoDoMaterial.value) return t(motivoDoMaterial.value.titulo);
  if (atencao.value) return t('AGENTS.JORNADA.PAGINA.SABE.ATENCAO');
  return ehSite(material.value)
    ? t('AGENTS.JORNADA.PAGINA.SABE.FALHA_SITE')
    : t('AGENTS.JORNADA.PAGINA.SABE.FALHA_ARQUIVO');
});
const textoDoMaterial = computed(() => {
  if (motivoDoMaterial.value) {
    return t(motivoDoMaterial.value.texto, { nome: props.nome, hora: '' });
  }
  if (atencao.value) {
    return (
      material.value.review?.reason ||
      t('AGENTS.JORNADA.PAGINA.SABE.ATENCAO_TEXTO', { nome: props.nome })
    );
  }
  return t('AGENTS.JORNADA.PAGINA.SABE.FALHA_TEXTO', { nome: props.nome });
});
// #3675 — o site que não deixa ler: depois de contar na conversa, "Já contei, pode tirar este site".
const jaContei = computed(() => Boolean(motivoDoMaterial.value?.jaContei));
const acoesDoMaterial = computed(() =>
  motivoDoMaterial.value
    ? motivoDoMaterial.value.acoes.map(acao => ({
        acao,
        rotulo: t(ROTULO_DA_ACAO[acao]),
      }))
    : [ACAO.ARQUIVO, ...(props.podeContar ? [ACAO.CONTAR] : [])].map(acao => ({
        acao,
        rotulo: t(ROTULO_DA_ACAO[acao]),
      }))
);
const AO_AGIR = {
  [ACAO.CONTAR]: () => emit('corrigir'),
  [ACAO.ARQUIVO]: id => emit('mandarOutro', id),
  [ACAO.FOTO]: id => emit('mandarOutro', id),
  [ACAO.ENDERECO]: id => emit('corrigirEndereco', id),
  [ACAO.LER]: id => emit('lerDeNovo', id, atual.value.id),
  [ACAO.CREDITO]: () =>
    window.open(COBRANCA_DA_OPENAI, '_blank', 'noopener,noreferrer'),
};
const agirNoMaterial = acao => AO_AGIR[acao](material.value.id);

const TIPOS_DO_SITE = ['paginas_de_fora', 'site_caiu'];
const site = computed(() =>
  TIPOS_DO_SITE.includes(atual.value?.tipo) ? atual.value.site || null : null
);
const caiuDeNovo = computed(() => atual.value?.tipo === 'site_caiu');
const deFora = computed(() => deForaNoCartao(site.value));
// Chaves estáticas, como as de cima. "As outras 14" e "a outra" (plural pelo número de fora).
const TEXTOS_DO_SITE = {
  titulo: d => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE.TITULO', d),
  paginas: d =>
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE.TEXTO', d, d.fora),
  tamanho: d =>
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE.TEXTO_TAMANHO', d, d.fora),
  caiuTitulo: d =>
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE_CAIU.TITULO', d, d.caiu),
  // #3675 — "{agente} já usa as outras 4" ou, com uma só lida, "já usa a página que você colou" (plural pelas lidas, como
  // na linha); o resto do texto, pelas que não abriram.
  caiuTexto: d =>
    t(
      'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE_CAIU.TEXTO',
      {
        ...d,
        usa: t(
          'AGENTS.JORNADA.PAGINA.SABE.SITE_LIDO.JA_USA',
          { nome: d.agente, lidas: d.lidas },
          d.lidas
        ),
      },
      d.caiu
    ),
  // #3672 — onde não há conversa (agente de cotação), o passo é ler de novo ou mandar um arquivo.
  caiuTextoSemConversa: d =>
    t(
      'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE_CAIU.TEXTO_SEM_CONVERSA',
      d,
      d.caiu
    ),
};
const dadosDoSite = computed(() => ({
  site: site.value.dominio,
  agente: props.nome,
  lidas: site.value.lidas.length,
  total: site.value.total,
  fora: site.value.deFora.length,
  teto: site.value.teto,
  caiu: site.value.caiu.length,
  pagina: nomeDaPagina(site.value.caiu[0]),
}));
const textos = computed(() => TEXTOS[`${chave.value}${sufixo.value}`]);
const titulo = computed(() => {
  if (material.value) return tituloDoMaterial.value;
  if (!site.value) return textos.value.titulo(dados.value);
  return caiuDeNovo.value
    ? TEXTOS_DO_SITE.caiuTitulo(dadosDoSite.value)
    : TEXTOS_DO_SITE.titulo(dadosDoSite.value);
});
const texto = computed(() => {
  if (material.value) return textoDoMaterial.value;
  if (!site.value) return textos.value.texto(dados.value);
  if (caiuDeNovo.value) {
    return props.podeContar
      ? TEXTOS_DO_SITE.caiuTexto(dadosDoSite.value)
      : TEXTOS_DO_SITE.caiuTextoSemConversa(dadosDoSite.value);
  }
  return site.value.peloTamanho
    ? TEXTOS_DO_SITE.tamanho(dadosDoSite.value)
    : TEXTOS_DO_SITE.paginas(dadosDoSite.value);
});
const MANDAR = {
  VAZIO: () => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.VAZIO.MANDAR'),
  OCR: () => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.OCR.MANDAR'),
  OCR_ARQUIVO: () =>
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.OCR.MANDAR_ARQUIVO'),
};
const mandar = computed(() => MANDAR[`${chave.value}${sufixo.value}`]());

const opcoesDaContradicao = computed(() =>
  (atual.value?.opcoes || []).map(opcao => ({
    valor: opcao.valor,
    titulo: opcao.diz,
    texto: t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.CONTRADICAO.ONDE', {
      onde: opcao.onde,
    }),
  }))
);

const salvando = computed(() => props.resolvendo === atual.value?.id);
const resolver = valor => emit('resolver', atual.value.id, valor);
const fonte = computed(() => atual.value?.fontes?.[0]);

// #3540 — o que ficou de fora de um arquivo: o botão diz o que mandar ("os slides 13 a 40", "o final"). Onde há conversa,
// contar o que importa vem antes: quem não sabe cortar o arquivo ainda chega ao fim.
const mandarResto = computed(() => {
  if (atual.value?.unidade === 'slides')
    return t(
      'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.MANDAR_SLIDES',
      dados.value
    );
  if (atual.value?.unidade === 'parte')
    return t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.MANDAR_PARTE');
  return t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.MANDAR');
});
// #3540 — "Já contei o que falta": quem contou na conversa o que ficou de fora tira o cartão de vez (o servidor guarda,
// Material::Resolver), e o aviso diz com o que {agente} responde agora.
const PRONTO_DA_UNIDADE = {
  slides: d =>
    t(
      'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.PRONTO_SLIDES',
      d,
      d.lidas
    ),
  parte: d =>
    t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.PRONTO_PARTE', d),
};
const jaConteiOResto = () => {
  const pronto =
    PRONTO_DA_UNIDADE[atual.value.unidade] ||
    (d => t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.PRONTO', d));
  emit('jaConteiOResto', atual.value.id, pronto(dados.value));
};
// O rodapé: no arquivo lido em parte, o texto do cartão já diz com o que {agente} responde; fica a dica de que a foto ou o
// print do que falta também serve, para quem não sabe cortar o arquivo.
const DICA_DA_UNIDADE = {
  slides: 'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.DICA_SLIDES',
  parte: 'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.DICA_PARTE',
};
const rodape = computed(() => {
  const dica =
    atual.value?.tipo === 'paginas_de_fora' &&
    DICA_DA_UNIDADE[atual.value.unidade];
  if (dica) return t(dica);
  return atual.value?.aviso
    ? t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.CONTINUA_AVISO', {
        agente: props.nome,
      })
    : t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.CONTINUA', {
        agente: props.nome,
      });
});
</script>

<template>
  <!-- Raiz sem v-if (regra vue/no-root-v-if); "contents" não cria caixa, então a gaveta não ganha espaço extra. -->
  <div class="contents">
    <section
      v-if="atual"
      data-um-problema
      :data-tipo="atual.tipo"
      :aria-label="t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.ROTULO')"
      class="flex flex-col gap-3 p-4 rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6"
    >
      <p
        class="flex items-center gap-2 m-0 text-xs font-semibold text-n-amber-11"
      >
        <span class="i-lucide-hand size-4" aria-hidden="true" />
        <span data-contagem>
          {{
            t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.CONTAGEM', {
              atual: problemas.length - fila.length + 1,
              total: problemas.length,
            })
          }}
        </span>
      </p>
      <p
        v-if="material"
        data-material
        class="flex items-center min-w-0 gap-2 m-0 text-sm font-medium text-n-slate-12"
      >
        <span
          :class="iconeDoMaterial"
          class="size-4 shrink-0 text-n-slate-11"
          aria-hidden="true"
        />
        <span class="line-clamp-2 [overflow-wrap:anywhere]">
          {{ nomeDoMaterial }}
        </span>
      </p>
      <h3 data-titulo class="m-0 text-base font-semibold text-n-slate-12">
        {{ titulo }}
      </h3>
      <p data-texto class="m-0 text-sm text-n-slate-12">{{ texto }}</p>

      <ul
        v-if="atual.tipo === 'sem_cabecalho' && atual.amostra?.length"
        data-amostra
        :aria-label="
          t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SEM_CABECALHO.AMOSTRA')
        "
        class="flex flex-wrap gap-1 p-0 m-0 list-none"
      >
        <li
          v-for="(celula, i) in atual.amostra"
          :key="i"
          class="px-2 py-1 font-mono text-xs rounded-md bg-n-solid-1 ring-1 ring-inset ring-n-weak text-n-slate-12"
        >
          {{ celula }}
        </li>
      </ul>

      <div
        v-if="site && !caiuDeNovo && deFora.nomes.length"
        class="flex flex-col gap-1"
      >
        <p
          :id="`de-fora-${atual.id}`"
          class="m-0 text-xs font-semibold text-n-slate-11"
        >
          {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE.DE_FORA') }}
        </p>
        <ul
          data-de-fora
          :aria-labelledby="`de-fora-${atual.id}`"
          class="flex flex-col gap-1 p-0 m-0 list-none"
        >
          <li
            v-for="(pagina, i) in deFora.nomes"
            :key="i"
            class="flex items-start min-w-0 gap-2 text-sm text-n-slate-12"
          >
            <span
              class="i-lucide-file size-4 shrink-0 mt-0.5 text-n-slate-11"
              aria-hidden="true"
            />
            <span class="truncate">{{ pagina }}</span>
          </li>
          <li
            v-if="deFora.mais"
            data-de-fora-mais
            class="text-sm text-n-slate-11 ps-6"
          >
            {{
              t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE.E_MAIS', {
                n: deFora.mais,
              })
            }}
          </li>
        </ul>
      </div>

      <EscolhaRadio
        v-if="atual.tipo === 'contradicao' && podeGerenciar"
        v-model="escolha"
        :rotulo="t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.CONTRADICAO.QUAL')"
        :opcoes="opcoesDaContradicao"
      />

      <div v-if="podeGerenciar" data-acoes class="flex flex-wrap gap-2">
        <template v-if="material">
          <AgenteBotao
            v-for="(item, posicao) in acoesDoMaterial"
            :key="item.acao"
            :data-acao="item.acao"
            :variante="posicao === 0 ? 'primario' : 'contorno'"
            :carregando="salvando && item.acao === ACAO.LER"
            @click="agirNoMaterial(item.acao)"
          >
            {{ item.rotulo }}
          </AgenteBotao>
          <AgenteBotao
            v-if="jaContei"
            :data-acao="ACAO.JA_CONTEI"
            variante="fantasma"
            class="-ms-4"
            icone="i-lucide-trash-2"
            @click="emit('jaContei', material.id)"
          >
            {{ t(rotuloDoJaContei(material)) }}
          </AgenteBotao>
        </template>
        <template v-else-if="atual.tipo === 'vazio' || atual.tipo === 'ocr'">
          <AgenteBotao
            data-acao="mandar-outro"
            @click="emit('mandarOutro', fonte)"
          >
            {{ mandar }}
          </AgenteBotao>
          <AgenteBotao
            v-if="atual.tipo === 'vazio'"
            data-acao="tirar"
            variante="contorno"
            @click="emit('tirar', fonte)"
          >
            {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.VAZIO.TIRAR') }}
          </AgenteBotao>
          <AgenteBotao
            v-else
            data-acao="escrever"
            variante="contorno"
            @click="emit('corrigir')"
          >
            {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.OCR.ESCREVER') }}
          </AgenteBotao>
        </template>
        <template v-else-if="atual.tipo === 'duplicado'">
          <AgenteBotao data-acao="um-so" @click="emit('tirar', atual.tirar)">
            {{
              t(
                'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.DUPLICADO.UM_SO',
                dados
              )
            }}
          </AgenteBotao>
          <AgenteBotao
            data-acao="os-dois"
            variante="contorno"
            :carregando="salvando"
            @click="resolver('os_dois')"
          >
            {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.DUPLICADO.OS_DOIS') }}
          </AgenteBotao>
        </template>
        <template v-else-if="atual.tipo === 'sem_cabecalho'">
          <AgenteBotao
            data-acao="mandar-outro"
            @click="emit('mandarOutro', fonte)"
          >
            {{
              t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SEM_CABECALHO.MANDAR')
            }}
          </AgenteBotao>
          <AgenteBotao
            data-acao="explicar"
            variante="contorno"
            @click="emit('corrigir')"
          >
            {{
              t(
                'AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SEM_CABECALHO.EXPLICAR'
              )
            }}
          </AgenteBotao>
        </template>
        <template v-else-if="caiuDeNovo && podeContar">
          <AgenteBotao data-acao="contar" @click="emit('corrigir')">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.MOTIVO.ACAO.CONTAR') }}
          </AgenteBotao>
          <AgenteBotao
            data-acao="ler"
            variante="contorno"
            icone="i-lucide-rotate-cw"
            :carregando="salvando"
            @click="emit('lerDeNovo', fonte, atual.id)"
          >
            {{ t('AGENTS.JORNADA.PAGINA.SABE.LER_DE_NOVO') }}
          </AgenteBotao>
        </template>
        <template v-else-if="caiuDeNovo">
          <AgenteBotao
            data-acao="ler"
            icone="i-lucide-rotate-cw"
            :carregando="salvando"
            @click="emit('lerDeNovo', fonte, atual.id)"
          >
            {{ t('AGENTS.JORNADA.PAGINA.SABE.LER_DE_NOVO') }}
          </AgenteBotao>
          <AgenteBotao
            data-acao="mandar-novo"
            variante="contorno"
            @click="emit('mandarNovo')"
          >
            {{ t('AGENTS.JORNADA.PAGINA.SABE.MOTIVO.ACAO.ARQUIVO') }}
          </AgenteBotao>
        </template>
        <div v-else-if="site" class="flex flex-col items-start gap-1">
          <AgenteBotao
            data-acao="ler-as-que-faltaram"
            icone="i-lucide-globe"
            :aria-describedby="`ler-nota-${atual.id}`"
            :carregando="salvando"
            @click="emit('lerAsQueFaltaram', fonte, atual.id)"
          >
            {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE.LER') }}
          </AgenteBotao>
          <p
            :id="`ler-nota-${atual.id}`"
            data-ler-nota
            class="m-0 text-sm text-n-slate-11"
          >
            {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.SITE.LER_NOTA') }}
          </p>
        </div>
        <!-- #3540 — as duas saídas do que ficou de fora: contar o que importa (onde há conversa) e o resto em outro
             arquivo, que tira o cartão quando chega (GavetaOQueSabe, `continua_de`). -->
        <template v-else-if="atual.tipo === 'paginas_de_fora'">
          <AgenteBotao
            v-if="podeContar"
            data-acao="contar"
            @click="emit('corrigir')"
          >
            {{ t('AGENTS.JORNADA.PAGINA.SABE.MOTIVO.ACAO.CONTAR') }}
          </AgenteBotao>
          <AgenteBotao
            data-acao="mandar-resto"
            :variante="podeContar ? 'contorno' : 'primario'"
            @click="emit('mandarResto', fonte)"
          >
            {{ mandarResto }}
          </AgenteBotao>
          <AgenteBotao
            v-if="podeContar"
            data-acao="ja-contei"
            variante="fantasma"
            class="-ms-4"
            :carregando="salvando"
            @click="jaConteiOResto"
          >
            {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PAGINAS.JA_CONTEI') }}
          </AgenteBotao>
        </template>
        <AgenteBotao
          v-else-if="atual.tipo === 'contradicao'"
          data-acao="usar"
          :inativo="escolha === null"
          :carregando="salvando"
          @click="resolver(escolha)"
        >
          {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.CONTRADICAO.USAR') }}
        </AgenteBotao>
      </div>

      <div class="flex flex-wrap items-center justify-between gap-2">
        <!-- No site, o texto do cartão já diz o que {agente} usa: o rodapé repetiria. -->
        <span v-if="site" aria-hidden="true" />
        <span v-else-if="!rodape" aria-hidden="true" />
        <p v-else data-continua class="m-0 text-sm text-n-slate-11">
          {{ rodape }}
        </p>
        <button
          type="button"
          data-pular
          class="px-1 text-sm font-semibold underline min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="pular"
        >
          {{ t('AGENTS.JORNADA.PAGINA.MATERIAL.PROBLEMA.PULAR') }}
        </button>
      </div>
    </section>
  </div>
</template>
