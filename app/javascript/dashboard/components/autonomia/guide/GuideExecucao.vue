<script setup>
import { ref, computed, nextTick, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import { useMapGetter } from 'dashboard/composables/store';
import { acoesFeitas, avisarContaMudou } from './contaMudou';
import useAutonomiaGuideStore, {
  motivoUtilizavel,
} from 'dashboard/store/modules/autonomiaGuide';
import Button from 'dashboard/components-next/button/Button.vue';
import BotoesDaCampanha from './BotoesDaCampanha.vue';
import GuidePasso from './GuidePasso.vue';

// O que o Guia FEZ num turno (#855), com o botão de desfazer. O Guia age sem
// pedir confirmação; o que protege a conta é poder voltar atrás por 5 dias.
// Este cartão aparece embaixo da resposta e na lista "Feito pelo Guia".
const props = defineProps({
  execucao: {
    type: Object,
    required: true,
  },
  // Na lista, a data diz QUANDO foi; embaixo da resposta, é agora.
  mostrarData: {
    type: Boolean,
    default: false,
  },
  // Do cartão que a pessoa confirmou: como parar o que ela ligou. Só no que o Desfazer não alcança.
  aviso: {
    type: String,
    default: '',
  },
  // Embaixo da última resposta, o que não deu certo tem um botão que pede de novo.
  resolve: {
    type: Boolean,
    default: false,
  },
});
const emit = defineEmits(['resolver']);

const { t, locale } = useI18n();
const router = useRouter();
const guia = useAutonomiaGuideStore();
const accountId = useMapGetter('getCurrentAccountId');

// Data e hora no formato do idioma de quem está olhando. O idioma vem como o
// Chatwoot guarda (`pt_BR`), e o Intl só aceita a tag BCP 47 (`pt-BR`): com o
// sublinhado ele lança RangeError, e o cartão "Feito pelo Guia" (com o
// Desfazer) não aparecia — no ambiente local o painel ficava em "Pensando…".
const quando = iso => {
  const idioma = locale.value.replaceAll('_', '-');
  const data = new Date(iso);
  const hora = new Intl.DateTimeFormat(idioma, { timeStyle: 'short' }).format(
    data
  );
  const meiaNoite = dia => new Date(dia).setHours(0, 0, 0, 0);
  const dias = Math.round((meiaNoite(data) - meiaNoite(Date.now())) / 864e5);
  // "Hoje" e "ontem" no idioma da pessoa; antes disso, o dia e o mês.
  const dia =
    dias >= -1
      ? new Intl.RelativeTimeFormat(idioma, { numeric: 'auto' }).format(
          dias,
          'day'
        )
      : new Intl.DateTimeFormat(idioma, {
          day: 'numeric',
          month: 'long',
        }).format(data);
  return `${dia.charAt(0).toLocaleUpperCase(idioma)}${dia.slice(1)}, ${hora}`;
};

const PAUSADA = 'ficou_pausada';

// Até quando dá para desfazer: o dia basta, e a hora só importa no último.
const prazo = iso => {
  const ate = new Date(iso);
  const hoje = ate.toDateString() === new Date().toDateString();
  return new Intl.DateTimeFormat(locale.value.replaceAll('_', '-'), {
    day: 'numeric',
    month: 'long',
    ...(hoje ? { hour: '2-digit', minute: '2-digit' } : {}),
  }).format(ate);
};

// Cópia local: o desfazer devolve a execução atualizada e o cartão passa a
// mostrar o desfecho sem depender de quem o desenhou.
const atual = ref({ ...props.execucao });
// Desfeita em outro lugar (a lista "Feito pelo Guia"): este cartão acompanha.
watch(
  () => props.execucao,
  nova => {
    atual.value = { ...nova };
  }
);
const desfazendo = ref(false);
// A campanha que está sendo cancelada agora.
const cancelando = ref(null);
const ocupado = computed(() => desfazendo.value || Boolean(cancelando.value));
const erro = ref('');
// Do cancelamento de um passo, o erro fica no passo.
const passoDoErro = ref(null);
const tituloRef = ref(null);
const passosRef = ref(null);

const passos = computed(() => {
  const todos = atual.value.passos || [];
  // "Feito pelo Guia" mostra o que foi feito; o que falhou ela viu na conversa. E
  // depois do Desfazer, "Não consegui fazer" pareceria falha dele.
  const soOFeito = props.mostrarData || atual.value.desfeita_em;
  return soOFeito && todos.some(passo => passo.ok)
    ? todos.filter(passo => passo.ok)
    : todos;
});
const conflitos = computed(() => atual.value.relatorio?.conflitos || []);
// #4085: cada passo que não voltou diz isso nele mesmo; aí a conta embaixo da lista sobra. O desfazer antigo e a tarefa
// longa não trazem o passo, e seguem com ela.
const noPasso = computed(
  () =>
    passos.value.some(passo => passo.ficou) &&
    conflitos.value.every(c => c.motivo === PAUSADA || 'passo' in c)
);
// O servidor explica alguns conflitos em frase (#2889); os sem frase ficam na
// contagem genérica de "alguém mexeu depois".
const textosDosConflitos = computed(() => [
  ...new Set(
    conflitos.value
      .filter(c => c.motivo !== PAUSADA)
      .map(c => c.texto)
      .filter(Boolean)
  ),
]);
// #4085: a automação que o ajuste de um bloco pausou e que não pôde voltar
// sozinha. O botão abre a automação, onde a pessoa vê o que mudou e liga.
const pausadas = computed(() =>
  conflitos.value.filter(c => c.motivo === PAUSADA)
);
// #4085: a campanha que ficou marcada, como ela está na conta. No lugar do Desfazer, o cancelar. A do cartão é a única
// dele; a que a pessoa pediu direto (#4082) vem no passo, e pode haver mais de uma.
const campanhaDe = passo => passo.campanha || atual.value.campanha;
const temBotao = campanha => Boolean(campanha?.cancela || campanha?.tela);
const naoVai = passo =>
  ['cancelada', 'apagada'].includes(campanhaDe(passo)?.situacao);
const parou = passo =>
  ['pausada', 'falhou', 'sem_data'].includes(campanhaDe(passo)?.situacao);
// #4085: a mensagem que já saiu, o que foi apagado de vez. A pessoa pediu, e o
// Desfazer não alcança: a tela diz no próprio passo.
const semVolta = computed(() =>
  passos.value.filter(passo => passo.ok && passo.sem_volta && !naoVai(passo))
);
const temPendencias = computed(() => (atual.value.pendencias || []).length > 0);
// Só faltou religar: o ajuste voltou inteiro, e o título diz o que falta.
const aLigar = computed(() => pausadas.value.filter(c => !c.ligada).length);
const soPausadas = computed(
  () =>
    pausadas.value.length > 0 &&
    pausadas.value.length === conflitos.value.length &&
    !temPendencias.value &&
    !semVolta.value.length &&
    atual.value.relatorio.desfeitas > 0
);
const conflitosSemTexto = computed(
  () => conflitos.value.filter(c => !c.texto).length
);
// #3140: "tudo voltou" só quando nada ficou. Com conflito, a frase de cima diz
// se voltou uma parte ou nada; antes ela dizia "tudo voltou" em verde logo
// acima do aviso de que algo ficou.
const tudoVoltou = computed(
  () => !conflitos.value.length && !semVolta.value.length
);
const tudoCerto = computed(
  () => tudoVoltou.value || (soPausadas.value && !aLigar.value)
);
const voltouParte = computed(() => atual.value.relatorio?.desfeitas > 0);
// O passo que voltou deixa de parecer feito. Com conflito que não diz de qual
// passo é, nenhum muda.
const voltou = passo =>
  passo.ok &&
  !passo.sem_volta &&
  Boolean(atual.value.desfeita_em) &&
  voltouParte.value &&
  !passo.ficou &&
  (noPasso.value ? !passo.pausou : !conflitos.value.length) &&
  !temPendencias.value;
const corDo = passo => {
  return voltou(passo) ? 'text-n-slate-11' : 'text-n-slate-12';
};
const iconeDo = passo => {
  if (!passo.ok) return 'i-lucide-x text-n-ruby-11';
  if (passo.ficou || parou(passo)) return 'i-lucide-info text-n-amber-11';
  if (naoVai(passo)) return 'i-lucide-undo-2 text-n-slate-11';
  return voltou(passo) ? 'i-lucide-undo-2' : 'i-lucide-check text-n-teal-11';
};
// Só quando algum fica: aí ela precisa saber qual ficou e qual voltou.
const situacaoDe = passo => {
  if (passo.detalhe) return passo.detalhe;
  // A frase da campanha já diz como ela está.
  if (passo.campanha) return '';
  // Com tudo falhado, o título já diz.
  if (!passo.ok)
    return passos.value.some(p => p.ok)
      ? t('AUTONOMIA_GUIDE.DONE.STEP_NOT_DONE')
      : '';
  if (!(semVolta.value.length || noPasso.value)) return '';
  if (passo.ficou && noPasso.value)
    return (
      passo.porque ||
      t(
        passo.ficou === 'parte'
          ? 'AUTONOMIA_GUIDE.DONE.STEP_KEPT_PART'
          : 'AUTONOMIA_GUIDE.DONE.STEP_KEPT'
      )
    );
  if (passo.sem_volta)
    return atual.value.desfazivel || atual.value.desfeita_em
      ? t('AUTONOMIA_GUIDE.DONE.STAYS')
      : '';
  return voltou(passo) ? t('AUTONOMIA_GUIDE.DONE.STEP_UNDONE') : '';
};
const falar = passo => {
  if (!passo.ok || voltou(passo) || campanhaDe(passo)) return '';
  return t('AUTONOMIA_GUIDE.DONE.STEP_OK');
};

// As linhas do cartão: passos iguais, na mesma situação, viram um só com a conta. A
// campanha e a mensagem ficam cada uma na sua.
const linhas = computed(() => {
  const juntas = new Map();
  passos.value.forEach((passo, indice) => {
    const sozinho = passo.campanha || passo.texto;
    const chave = sozinho
      ? indice
      : [passo.frase, iconeDo(passo), situacaoDe(passo)].join('|');
    const linha = juntas.get(chave);
    if (linha) linha.vezes += 1;
    else juntas.set(chave, { passo, indice, vezes: 1 });
  });
  return [...juntas.values()];
});
// O que a pessoa precisa saber sem abrir a lista: o que falhou, o que não volta e a campanha.
const NOTAVEIS = [
  ['falhou', passo => !passo.ok],
  ['ficou', passo => Boolean(passo.ficou)],
  ['semVolta', passo => Boolean(passo.sem_volta) && !passo.campanha],
];
const tipoDe = ({ passo }) => NOTAVEIS.find(([, vale]) => vale(passo))?.[0];
const comuns = computed(() =>
  linhas.value.filter(linha => !tipoDe(linha) && !linha.passo.campanha)
);
// Com poucas linhas não há o que esconder. Com muitas, o cartão chega fechado: o
// Desfazer não pode ficar embaixo de uma lista de várias telas.
const MAX_LINHAS = 3;
const resumido = computed(() => comuns.value.length > MAX_LINHAS);
const aberta = ref(false);
const muitas = computed(() =>
  NOTAVEIS.map(([tipo]) => ({
    tipo,
    linhas: linhas.value.filter(linha => tipoDe(linha) === tipo),
  })).filter(grupo => grupo.linhas.length > MAX_LINHAS)
);
const naConta = linha =>
  muitas.value.some(grupo => grupo.linhas.includes(linha));
// Na lista "Feito pelo Guia" não há a resposta em cima: as primeiras dizem do que se trata.
const AMOSTRA = 2;
const amostra = computed(() =>
  props.mostrarData && resumido.value ? comuns.value.slice(0, AMOSTRA) : []
);
const temLista = computed(() => resumido.value || muitas.value.length > 0);
const naLista = computed(() => {
  const dela = linhas.value.filter(
    linha =>
      naConta(linha) ||
      (resumido.value &&
        comuns.value.includes(linha) &&
        !amostra.value.includes(linha))
  );
  // O que falhou vem primeiro.
  return [
    ...dela.filter(({ passo }) => !passo.ok),
    ...dela.filter(({ passo }) => passo.ok),
  ];
});
// O que não voltou vem antes do que voltou.
const aVista = computed(() => {
  const dela = linhas.value.filter(linha => !naLista.value.includes(linha));
  return [
    ...dela.filter(({ passo }) => passo.ficou),
    ...dela.filter(({ passo }) => !passo.ficou),
  ];
});
const quantasDe = grupo =>
  grupo.linhas.reduce((soma, { vezes }) => soma + vezes, 0);
const soMensagens = grupo => grupo.every(({ passo }) => passo.texto);
const contaDe = grupo => {
  const count = quantasDe(grupo);
  if (grupo.tipo === 'falhou')
    return t('AUTONOMIA_GUIDE.DONE.MANY_FAILED', { count });
  if (grupo.tipo === 'ficou')
    return t('AUTONOMIA_GUIDE.DONE.MANY_KEPT', { count });
  return soMensagens(grupo.linhas)
    ? t('AUTONOMIA_GUIDE.DONE.MANY_MESSAGES', { count })
    : t('AUTONOMIA_GUIDE.DONE.MANY_STAY', { count });
};
const feitos = computed(() => passos.value.filter(passo => passo.ok).length);
// Depois do Desfazer, o título é o desfecho dele.
const desfecho = computed(() => {
  if (tudoVoltou.value) return t('AUTONOMIA_GUIDE.DONE.UNDONE');
  if (soPausadas.value)
    return aLigar.value
      ? t('AUTONOMIA_GUIDE.DONE.UNDONE_TURN_ON', aLigar.value)
      : t('AUTONOMIA_GUIDE.DONE.UNDONE_ALL_ON');
  if (!voltouParte.value) return t('AUTONOMIA_GUIDE.DONE.UNDONE_NONE');
  const count = passos.value.filter(voltou).length;
  return count
    ? t('AUTONOMIA_GUIDE.DONE.UNDONE_COUNT', { count, total: feitos.value })
    : t('AUTONOMIA_GUIDE.DONE.UNDONE_PARTIAL');
});
const titulo = computed(() => {
  if (atual.value.desfeita_em) return desfecho.value;
  if (!feitos.value) return t('AUTONOMIA_GUIDE.DONE.TITLE_NONE');
  return temLista.value
    ? t(
        'AUTONOMIA_GUIDE.DONE.TITLE_COUNT',
        { count: feitos.value },
        feitos.value
      )
    : t('AUTONOMIA_GUIDE.DONE.TITLE');
});
const tituloVerde = computed(() =>
  atual.value.desfeita_em ? tudoCerto.value : feitos.value > 0
);
const rotuloDoDesfazer = computed(() => {
  if (desfazendo.value) return t('AUTONOMIA_GUIDE.DONE.UNDOING');
  if (semVolta.value.length) return t('AUTONOMIA_GUIDE.DONE.UNDO_REST');
  return feitos.value > 1
    ? t('AUTONOMIA_GUIDE.DONE.UNDO_ALL')
    : t('AUTONOMIA_GUIDE.DONE.UNDO');
});
// O número do botão é o de linhas que ele abre, com as repetidas contadas.
const rotuloDaLista = computed(() => {
  if (aberta.value) return t('AUTONOMIA_GUIDE.DONE.HIDE');
  if (naLista.value.some(({ passo }) => !passo.ok))
    return t('AUTONOMIA_GUIDE.DONE.SEE_LIST');
  const count = quantasDe({ linhas: naLista.value });
  if (soMensagens(naLista.value))
    return t('AUTONOMIA_GUIDE.DONE.SEE_MESSAGES', { count });
  return count === feitos.value
    ? t('AUTONOMIA_GUIDE.DONE.SEE_ALL', { count })
    : t('AUTONOMIA_GUIDE.DONE.SEE_OTHERS', { count });
});
const falhas = computed(() => [
  ...new Set(passos.value.filter(p => !p.ok).map(p => p.frase)),
]);
const resolver = () =>
  emit(
    'resolver',
    t('AUTONOMIA_GUIDE.DONE.FIX_REQUEST', { frases: falhas.value.join(' ') })
  );
const linhaNaTela = ({ passo, indice, vezes }) => ({
  id: `guia-feito-${atual.value.id}-${indice}`,
  passo,
  vezes,
  icone: iconeDo(passo),
  situacao: situacaoDe(passo),
  falado: falar(passo),
  temBotao: temBotao(passo.campanha),
  cancelando: Boolean(passo.campanha) && cancelando.value === passo.campanha,
  ocupado: ocupado.value,
  erro:
    passo.campanha && passoDoErro.value === passo.campanha.passo
      ? erro.value
      : '',
});

const podeDesfazer = computed(() => atual.value.desfazivel && !ocupado.value);

const verELigar = id =>
  router.push({
    name: 'automacoes_guia_editar',
    params: { accountId: accountId.value, id },
    query: { ligar: '1' },
  });

// Um toque cancela. O servidor devolve a campanha como ela ficou: se não deu, o botão continua.
const cancelarCampanha = async campanha => {
  if (ocupado.value) return;
  cancelando.value = campanha;
  erro.value = '';
  const { passo } = campanha;
  passoDoErro.value = passo ?? null;
  try {
    const { data } = await (passo === undefined
      ? AutonomiaGuideAPI.cancelarCampanha(atual.value.id)
      : AutonomiaGuideAPI.cancelarCampanhaDoPasso(atual.value.id, passo));
    atual.value = data.execucao;
    guia.atualizarExecucao(data.execucao);
    avisarContaMudou(acoesFeitas(data.execucao));
    const ficou = passos.value
      .map(campanhaDe)
      .find(item => item?.passo === passo);
    if (ficou?.cancela) {
      erro.value = t('AUTONOMIA_GUIDE.DONE.CANCEL_CAMPAIGN_FAILED');
      return;
    }
    if (['saindo', 'saiu'].includes(ficou?.situacao))
      erro.value = t('AUTONOMIA_GUIDE.DONE.CANCEL_CAMPAIGN_TOO_LATE');
    // O botão sai da tela: o foco vai para como a campanha ficou.
    await nextTick();
    passosRef.value?.focus();
  } catch {
    erro.value = t('AUTONOMIA_GUIDE.DONE.CANCEL_CAMPAIGN_FAILED');
  } finally {
    cancelando.value = null;
  }
};

const desfazer = async () => {
  if (!podeDesfazer.value) return;
  desfazendo.value = true;
  erro.value = '';
  passoDoErro.value = null;
  try {
    const { data } = await AutonomiaGuideAPI.desfazer(atual.value.id);
    atual.value = data.execucao;
    guia.atualizarExecucao(data.execucao);
    avisarContaMudou(acoesFeitas(data.execucao));
    // O botão Desfazer sai da tela: o foco vai para o resultado.
    await nextTick();
    tituloRef.value?.focus();
  } catch (error) {
    erro.value =
      motivoUtilizavel(error?.response?.data?.error) ||
      t('AUTONOMIA_GUIDE.DONE.UNDO_FAILED');
  } finally {
    desfazendo.value = false;
  }
};
</script>

<template>
  <div
    class="rounded-xl border border-n-weak bg-n-solid-1 p-4 flex flex-col gap-2"
  >
    <div>
      <p
        ref="tituloRef"
        tabindex="-1"
        class="mb-0 text-sm font-medium focus:outline-none"
        :class="tituloVerde ? 'text-n-teal-11' : 'text-n-slate-12'"
        data-test="titulo"
      >
        {{ titulo }}
      </p>
      <p
        v-if="mostrarData"
        data-test="data"
        class="mb-0 text-sm text-n-slate-11"
      >
        {{ quando(atual.criada_em) }}
      </p>
    </div>
    <ul
      ref="passosRef"
      tabindex="-1"
      class="flex flex-col gap-3 mb-0 list-none p-0 empty:hidden focus:outline-none"
    >
      <GuidePasso
        v-for="linha in aVista"
        :key="linha.indice"
        v-bind="linhaNaTela(linha)"
        :class="corDo(linha.passo)"
        @cancelar="cancelarCampanha(linha.passo.campanha)"
      />
      <li
        v-for="grupo in muitas"
        :key="grupo.tipo"
        data-test="muitas"
        class="flex items-start gap-2 text-sm text-n-slate-12"
      >
        <span
          class="size-4 shrink-0 mt-0.5"
          :class="
            grupo.tipo === 'falhou'
              ? 'i-lucide-x text-n-ruby-11'
              : 'i-lucide-info text-n-amber-11'
          "
          aria-hidden="true"
        />
        {{ contaDe(grupo) }}
      </li>
    </ul>
    <Button
      v-if="resolve && falhas.length && !atual.desfeita_em"
      data-resolver
      :label="
        falhas.length > 1
          ? $t('AUTONOMIA_GUIDE.DONE.FIX_MANY')
          : $t('AUTONOMIA_GUIDE.DONE.FIX')
      "
      class="self-start mt-2 min-h-11"
      faded
      @click="resolver"
    />
    <p
      v-if="aviso && semVolta.length"
      data-test="aviso"
      class="mb-0 text-sm text-n-slate-12"
    >
      {{ aviso }}
    </p>
    <p
      v-if="temPendencias && !atual.desfeita_em"
      class="mb-0 text-sm text-n-amber-11"
    >
      {{ $t('AUTONOMIA_GUIDE.DONE.PARTIAL') }}
    </p>
    <template v-if="atual.desfeita_em">
      <ul
        v-if="textosDosConflitos.length && !noPasso"
        class="flex flex-col gap-1 mb-0 list-none p-0 text-sm text-n-amber-11"
      >
        <li v-for="texto in textosDosConflitos" :key="texto">{{ texto }}</li>
      </ul>
      <div v-if="pausadas.length" class="flex flex-col gap-4">
        <div
          v-for="pausada in pausadas"
          :key="pausada.id"
          data-test="pausada"
          class="flex flex-col items-start gap-3"
        >
          <p class="max-w-full mb-0 text-sm break-words text-n-slate-12">
            {{
              pausada.ligada
                ? $t('AUTONOMIA_GUIDE.DONE.IS_ON', { name: pausada.nome })
                : pausada.texto
            }}
          </p>
          <Button
            v-if="!pausada.ligada"
            :label="$t('AUTONOMIA_GUIDE.DONE.SEE_AND_TURN_ON')"
            :aria-label="
              $t('AUTONOMIA_GUIDE.DONE.SEE_AND_TURN_ON_NAMED', {
                name: pausada.nome,
              })
            "
            :faded="pausadas.length > 1"
            icon="i-lucide-arrow-right"
            trailing-icon
            class="min-h-11"
            @click="verELigar(pausada.id)"
          />
        </div>
      </div>
      <p
        v-if="conflitosSemTexto && !noPasso"
        class="mb-0 text-sm text-n-amber-11"
      >
        {{ $t('AUTONOMIA_GUIDE.DONE.CONFLICTS', { count: conflitosSemTexto }) }}
      </p>
    </template>
    <p
      v-if="erro && passoDoErro === null"
      role="alert"
      class="mt-2 mb-0 text-sm text-n-ruby-11"
    >
      {{ erro }}
    </p>
    <BotoesDaCampanha
      v-if="temBotao(atual.campanha)"
      :campanha="atual.campanha"
      :cancelando="cancelando === atual.campanha"
      :ocupado="ocupado"
      @cancelar="cancelarCampanha(atual.campanha)"
    />
    <div v-if="atual.desfazivel" class="flex flex-wrap items-center gap-2 mt-4">
      <Button
        :label="rotuloDoDesfazer"
        :is-loading="desfazendo"
        :aria-disabled="desfazendo"
        icon="i-lucide-undo-2"
        class="min-h-11"
        slate
        faded
        @click="desfazer"
      />
      <span v-if="!desfazendo" class="text-sm text-balance text-n-slate-11">
        {{
          $t('AUTONOMIA_GUIDE.DONE.UNTIL', { quando: prazo(atual.expira_em) })
        }}
      </span>
    </div>
    <template v-if="temLista">
      <Button
        data-ver-lista
        :label="rotuloDaLista"
        :aria-expanded="aberta ? 'true' : 'false'"
        :icon="aberta ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        trailing-icon
        class="self-start min-h-11"
        :class="{ '-mb-3': !aberta, 'mt-2': atual.desfazivel }"
        link
        @click="aberta = !aberta"
      />
      <ul
        v-if="aberta"
        data-test="lista"
        class="flex flex-col gap-3 mb-0 list-none p-0"
      >
        <GuidePasso
          v-for="linha in naLista"
          :key="linha.indice"
          v-bind="linhaNaTela(linha)"
          :class="corDo(linha.passo)"
        />
      </ul>
    </template>
  </div>
</template>
