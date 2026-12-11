<script setup>
import { computed, onBeforeUnmount, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import Button from 'dashboard/components-next/button/Button.vue';
import AutomacoesAPI from 'dashboard/api/autonomia/automacoes';
import Input from 'dashboard/components-next/input/Input.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import LivreDuracao from './LivreDuracao.vue';
import LivreSelecao from './LivreSelecao.vue';
import LivreMudanca from './LivreMudanca.vue';
import { mostraNaFrequencia } from '../recorrente';
import {
  destinoDaChave,
  nomeDeQuemAdministra,
} from 'dashboard/components-next/conversa-canal/ligacao/ligacao';

// #2499 — o gatilho no "Alterar": o seletor, agrupado quando há mais de um
// grupo (conversa e mensagem, card do funil), e o que o gatilho escolhido pede
// pelo catálogo (`parametros`): a etapa, agrupada pelo funil, ou o funil
// (vazio = todos). Os de card só chegam aqui com a flag e para quem pode mexer
// no funil. Os de tempo (PR3a) pedem também os dias, o campo de data do alvo,
// antes ou depois e a hora. O lembrete antes da reunião (#2709) pede quanto
// tempo antes. O recorrente (#2635, G7) pede a frequência, o dia (da semana ou
// do mês, conforme a frequência), a hora e a seleção dos cards ou contatos
// (LivreSelecao). O "card atualizado" (G27, #2661) pede a mudança: o campo do
// card, a condição e o valor (LivreMudanca). #2680: no gatilho de card ou de
// contato, a caixa por onde a mensagem abre a conversa de quem ainda não tem uma.
// G60: a página de agenda de reserva, para o link da agenda quando ninguém atende.
// G50: no gatilho que aceita (`se_repetir` no catálogo), o que fazer quando ele
// acontece de novo com a automação ainda esperando no mesmo card ou conversa.
// G10 (F8.7): a etiqueta posta ou tirada pede a etiqueta, pelo nome (é assim
// que a conversa e o contato a guardam).
// #3097: o "entrou num grupo de compra" pede o grupo (useEscolhasDosGatilhos:
// os da lista de Relacionamentos, com os nomes pelas faixas da conta), diz
// quem entra nele e que só vale para quem entra depois de ligar.
const props = defineProps({
  modelValue: { type: Object, default: null },
  gatilhos: { type: Array, required: true },
  // { funis: [{ value, label }], etapas: [{ label, options }],
  //   campos: { 'Crm::Card': [{ value, label }], Contact: [...] },
  //   caixas: [{ value, label }] (as que abrem conversa, #2680) }
  escolhas: { type: Object, default: () => ({}) },
  // As escolhas da conta (useOpcoesDaConta): pessoas, etiquetas, atributos.
  opcoes: { type: Object, default: () => ({}) },
  // #3637: o resumo das ligações na conta ('ativo' ou 'sem_chave'), que o
  // catálogo manda junto; decide o aviso do gatilho do resumo.
  resumoDasLigacoes: { type: String, default: null },
});

const emit = defineEmits(['update:modelValue']);

const { t } = useI18n();
const idTipo = useId();
const idCaixa = useId();
const idAgenda = useId();
const idRepetir = useId();
const idAvisoDaLigacao = useId();

const opcao = item => ({ value: item.tipo, label: t(item.frase) });
const grupos = computed(() => {
  const nomes = [...new Set(props.gatilhos.map(item => item.grupo))];
  if (nomes.length < 2) return null;
  return nomes.map(grupo => ({
    label: t(
      `AUTOMACAO_LIVRE.GRUPOS_DO_GATILHO.${(grupo || '').toUpperCase()}`
    ),
    options: props.gatilhos.filter(item => item.grupo === grupo).map(opcao),
  }));
});
// Não se chama `opcoes`: o nome esconderia, no template, a prop das escolhas da
// conta (pessoas, etiquetas) que a seleção e a etiqueta leem.
const tiposDeGatilho = computed(() => props.gatilhos.map(opcao));

const entradaDo = tipo => props.gatilhos.find(item => item.tipo === tipo);
const pedePeca = (item, peca) =>
  (item?.parametros || []).some(parametro => parametro.peca === peca);

// "Quem entra: ..." com a explicação do grupo escolhido, para a pessoa saber
// quem vai receber antes de ligar.
const quemEntra = nome => {
  const explicacao =
    props.escolhas.quemEntraNoGrupo?.[props.modelValue?.[nome]];
  return explicacao
    ? t('RELACIONAMENTOS_COMPRAS.GATILHO.QUEM_ENTRA', { explicacao })
    : '';
};

const entrada = computed(() => entradaDo(props.modelValue?.tipo));
const pede = peca => pedePeca(entrada.value, peca);
const parametros = computed(() =>
  (entrada.value?.parametros || []).filter(parametro =>
    mostraNaFrequencia(parametro.nome, props.modelValue?.frequencia)
  )
);
// O aviso de mover a etapa vale para "entrou" e "saiu da etapa". O "parado na
// etapa" pede a etapa, mas é de tempo (pede os dias) e tem o aviso dele.
const deEtapa = computed(() => pede('etapa') && !pede('dias'));
const avisoDeTempo = computed(() => {
  if (pede('antes')) return 'AUTOMACAO_LIVRE.GATILHO_DE_TEMPO.AVISO_LEMBRETE';
  if (pede('frequencia')) {
    // G39: o "uma vez só" não tem dia 29 a 31 nem vez anterior.
    if (props.modelValue?.frequencia === 'uma_vez')
      return pede('selecao')
        ? 'AUTOMACAO_LIVRE.GATILHO_RECORRENTE.AVISO_UMA_VEZ'
        : 'AUTOMACAO_LIVRE.GATILHO_RECORRENTE.AVISO_UMA_VEZ_CONTA';
    return pede('selecao')
      ? 'AUTOMACAO_LIVRE.GATILHO_RECORRENTE.AVISO'
      : 'AUTOMACAO_LIVRE.GATILHO_RECORRENTE.AVISO_CONTA';
  }
  if (pede('campo')) return 'AUTOMACAO_LIVRE.GATILHO_DE_TEMPO.AVISO_DATA';
  if (pede('dias')) return 'AUTOMACAO_LIVRE.GATILHO_DE_TEMPO.AVISO_PARADO';
  if (pede('mudanca')) return 'AUTOMACAO_LIVRE.MUDANCA.AVISO';
  return null;
});

// #3637: os gatilhos da ligação dizem o que conta, em cinza (explicação). O do
// resumo sem a chave da OpenAI da conta nunca dispara: aí o aviso é âmbar e leva
// a ativar o resumo (quem troca a chave) ou diz a quem pedir (os outros). A
// página da chave abre noutra aba, sem "voltar" (a automação montada fica nesta);
// quando esta aba volta a aparecer, o editor pergunta de novo e o aviso muda sozinho.
// Quem fechou a outra aba sem colar a chave abre a página de novo pelo mesmo botão.
const L = 'AUTOMACAO_LIVRE.GATILHO_DE_LIGACAO';
const RESUMO_PRONTO = 'ligacao.encerrada_com_resumo';
const AVISOS_DA_LIGACAO = {
  'ligacao.recebida': `${L}.AVISO_RECEBIDA`,
  'ligacao.perdida': `${L}.AVISO_PERDIDA`,
  [RESUMO_PRONTO]: `${L}.AVISO_COM_RESUMO`,
};
const router = useRouter();
const agentes = useMapGetter('agents/getAgents');
const resolveAChave = usePermissionGranted('integration_manage');
const resumoRelido = ref(null);
const foiAtivar = ref(false);
const resumoSemChave = computed(
  () =>
    props.modelValue?.tipo === RESUMO_PRONTO &&
    (resumoRelido.value || props.resumoDasLigacoes) === 'sem_chave'
);
const avisoDaLigacao = computed(() => {
  if (!resumoSemChave.value) {
    const chave = AVISOS_DA_LIGACAO[props.modelValue?.tipo];
    return chave ? t(chave) : null;
  }
  if (foiAtivar.value) return t(`${L}.RESUMO_NOUTRA_ABA`);
  if (resolveAChave.value) return t(`${L}.RESUMO_SEM_CHAVE`);
  return t(`${L}.RESUMO_SEM_CHAVE_EQUIPE`, {
    nome:
      nomeDeQuemAdministra(agentes.value) ||
      t('LIGACAO_NO_PAINEL.GRAVACAO.QUEM_ADMINISTRA'),
  });
});
const reler = () => {
  if (document.visibilityState !== 'visible') return;
  AutomacoesAPI.passos()
    .then(({ data }) => {
      resumoRelido.value = data.resumo_das_ligacoes;
    })
    .catch(() => {});
};
const ativarOResumo = () => {
  const { rota } = destinoDaChave('sem_chave');
  window.open(router.resolve(rota).href, '_blank', 'noopener');
  if (!foiAtivar.value) document.addEventListener('visibilitychange', reler);
  foiAtivar.value = true;
};
onBeforeUnmount(() => document.removeEventListener('visibilitychange', reler));

// Dias: o "parado" conta de 1 dia em diante; o de data aceita 0 (o próprio dia).
const MAXIMO_DE_DIAS = 365;
const minimoDeDias = computed(() => (pede('campo') ? 0 : 1));
const lerDias = texto => {
  if (texto === '') return null;
  const dias = Math.trunc(Number(texto));
  if (!Number.isFinite(dias)) return minimoDeDias.value;
  return Math.min(Math.max(dias, minimoDeDias.value), MAXIMO_DE_DIAS);
};

const HORAS_DO_DIA = 24;
const horas = computed(() =>
  Array.from({ length: HORAS_DO_DIA }, (_, hora) => ({
    value: hora,
    label: t('AUTOMACAO_LIVRE.GATILHO_DE_TEMPO.HORA', { hora }),
  }))
);
const quando = computed(() =>
  ['antes', 'depois'].map(valor => ({
    value: valor,
    label: t(`AUTOMACAO_LIVRE.QUANDO_DA_DATA.${valor.toUpperCase()}`),
  }))
);
const FREQUENCIAS = ['diaria', 'semanal', 'mensal', 'uma_vez'];
const frequencias = computed(() =>
  FREQUENCIAS.map(valor => ({
    value: valor,
    label: t(`AUTOMACAO_LIVRE.GATILHO_RECORRENTE.${valor.toUpperCase()}`),
  }))
);
const DIAS_NA_SEMANA = 7;
const diasDaSemana = computed(() =>
  Array.from({ length: DIAS_NA_SEMANA }, (_, dia) => ({
    value: dia,
    label: t(`AUTOMACAO_LIVRE.GATILHO_RECORRENTE.DIAS_DA_SEMANA.${dia}`),
  }))
);
const DIAS_NO_MES = 31;
const diasDoMes = computed(() =>
  Array.from({ length: DIAS_NO_MES }, (_, i) => ({
    value: i + 1,
    label: t('AUTOMACAO_LIVRE.GATILHO_RECORRENTE.DIA_DO_MES', { dia: i + 1 }),
  }))
);
// #2678: a data vale uma vez (com o ano) ou todo ano (só dia e mês). "Uma vez"
// é a ausência da chave na receita.
const repete = computed(() =>
  ['uma_vez', 'todo_ano'].map(valor => ({
    value: valor,
    label: t(`AUTOMACAO_LIVRE.REPETE_DA_DATA.${valor.toUpperCase()}`),
  }))
);
// Os campos de data do alvo do gatilho: do card ou do contato.
const campos = computed(
  () => props.escolhas.campos?.[entrada.value?.alvo] || []
);

// O que já vem escolhido ao trocar o tipo: o "parado" em 3 dias; o de data, 30
// dias antes, a partir das 8h; o recorrente, todo dia às 8h, sem seleção (a
// pessoa escolhe; vazia, não salva).
const PADRAO_DO_PARADO = { dias: 3 };
const PADRAO_DA_DATA = { dias: 30, quando: 'antes', hora: 8 };
const PADRAO_DO_LEMBRETE = { antes: { valor: 1, unidade: 'dias' } };
const PADRAO_DO_RECORRENTE = { frequencia: 'diaria', hora: 8, selecao: {} };
// O da conta não tem seleção: roda uma vez por ocorrência.
const PADRAO_DA_CONTA = { frequencia: 'diaria', hora: 8 };
// O card atualizado começa em "mudou"; o campo, a pessoa escolhe.
const PADRAO_DA_MUDANCA = { mudanca: { condicao: 'mudou' } };
const padraoDo = tipo => {
  const item = entradaDo(tipo);
  if (pedePeca(item, 'antes')) return PADRAO_DO_LEMBRETE;
  if (pedePeca(item, 'frequencia'))
    return pedePeca(item, 'selecao') ? PADRAO_DO_RECORRENTE : PADRAO_DA_CONTA;
  if (pedePeca(item, 'campo')) return PADRAO_DA_DATA;
  if (pedePeca(item, 'dias')) return PADRAO_DO_PARADO;
  if (pedePeca(item, 'mudanca')) return PADRAO_DA_MUDANCA;
  return {};
};

const funis = computed(() => [
  { value: '', label: t('AUTOMACAO_LIVRE.GATILHO_DO_CARD.TODOS_OS_FUNIS') },
  ...(props.escolhas.funis || []),
]);
// As unidades do "quanto tempo antes" (as mesmas do esperar).
const UNIDADES = ['minutos', 'horas', 'dias'].map(valor => ({
  valor,
  frase: `AUTOMACAO_LIVRE.UNIDADES.${valor.toUpperCase()}`,
}));
// G32: a página de agendamento da reunião ("a reunião da renovação").
const paginas = computed(() => [
  {
    value: '',
    label: t('AUTOMACAO_LIVRE.GATILHO_DE_REUNIAO.QUALQUER_PAGINA'),
  },
  ...(props.escolhas.paginas || []),
]);

// #2680: só card e contato podem não ter conversa; a do gatilho de conversa
// já existe.
const ALVOS_SEM_CONVERSA = ['Crm::Card', 'Contact'];
const podeNaoTerConversa = tipo =>
  ALVOS_SEM_CONVERSA.includes(entradaDo(tipo)?.alvo);
const abreConversa = computed(() => podeNaoTerConversa(props.modelValue?.tipo));
const caixasDaConversa = computed(() => [
  { value: '', label: t('AUTOMACAO_LIVRE.CONVERSA_NOVA.NENHUMA') },
  ...(props.escolhas.caixas || []),
]);

// G50: "Não começa outra vez" é a ausência da chave na receita.
const COMECA_OUTRA = 'comeca_outra';
const podeRepetir = tipo => Boolean(entradaDo(tipo)?.se_repetir);
const repetir = computed(() => podeRepetir(props.modelValue?.tipo));
const opcoesDeRepetir = computed(() =>
  ['ignora', COMECA_OUTRA].map(valor => ({
    value: valor,
    label: t(`AUTOMACAO_LIVRE.SE_REPETIR.${valor.toUpperCase()}`),
  }))
);

// G60 (decisão 10): a página fixa do link da agenda quando ninguém atende.
// Vale onde há conversa, card ou contato; só aparece para quem lê as páginas
// (a lista vem vazia para quem não lê).
const ALVOS_DA_AGENDA = ['Conversation', 'Crm::Card', 'Contact'];
const temAgenda = tipo => ALVOS_DA_AGENDA.includes(entradaDo(tipo)?.alvo);
const pedeAgendaDeReserva = computed(
  () =>
    temAgenda(props.modelValue?.tipo) &&
    ((props.escolhas.paginas || []).length > 0 ||
      Boolean(props.modelValue?.agenda_de_reserva))
);
const paginasDeReserva = computed(() => [
  { value: '', label: t('AUTOMACAO_LIVRE.AGENDA_DE_RESERVA.NENHUMA') },
  ...(props.escolhas.paginas || []),
]);

// Trocar o tipo apaga o que o anterior pedia (etapa, funil), mas mantém os
// filtros: o painel mostra o que entra e o que sai deles. A caixa da conversa
// nova fica enquanto o novo gatilho também pode não ter conversa; a página de
// reserva, enquanto ele tem conversa, card ou contato; o "começa outra vez",
// enquanto o novo gatilho também aceita.
const trocarTipo = tipo => {
  const {
    filtros,
    conversa_nova: conversaNova,
    agenda_de_reserva: agendaDeReserva,
    se_repetir: seRepetir,
  } = props.modelValue || {};
  const novo = {
    tipo,
    ...padraoDo(tipo),
    ...(conversaNova && podeNaoTerConversa(tipo)
      ? { conversa_nova: conversaNova }
      : {}),
    ...(agendaDeReserva && temAgenda(tipo)
      ? { agenda_de_reserva: agendaDeReserva }
      : {}),
    ...(seRepetir && podeRepetir(tipo) ? { se_repetir: seRepetir } : {}),
  };
  emit('update:modelValue', filtros ? { ...novo, filtros } : novo);
};
// Trocar a frequência troca o dia que ela pede: segunda no semanal, dia 1 no
// mensal; o diário não pede dia, e o "uma vez" espera a pessoa escolher a data.
const DIA_PADRAO = { semanal: { dia_da_semana: 1 }, mensal: { dia_do_mes: 1 } };
const trocarFrequencia = frequencia => {
  const {
    dia_da_semana: _semana,
    dia_do_mes: _mes,
    data: _data,
    ...resto
  } = props.modelValue || {};
  emit('update:modelValue', {
    ...resto,
    frequencia,
    ...DIA_PADRAO[frequencia],
  });
};
// Sem escolha (o funil vazio), a chave não vai na receita.
const mudar = (nome, valor) => {
  const { [nome]: _antes, ...resto } = props.modelValue || {};
  emit(
    'update:modelValue',
    valor === '' || valor === null ? resto : { ...resto, [nome]: valor }
  );
};
</script>

<template>
  <div class="flex flex-col gap-4" data-peca="gatilho">
    <div class="flex flex-col gap-1.5">
      <label :for="idTipo" class="text-sm font-medium text-n-slate-12">
        {{ $t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.TIPO_GATILHO') }}
      </label>
      <ChoiceSelect
        :model-value="modelValue?.tipo || ''"
        :trigger-id="idTipo"
        :aria-label="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.TIPO_GATILHO')"
        :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
        :options="tiposDeGatilho"
        :groups="grupos || []"
        :described-by="avisoDaLigacao ? idAvisoDaLigacao : undefined"
        @update:model-value="trocarTipo"
      />
    </div>

    <div
      v-for="parametro in parametros"
      :key="parametro.nome"
      class="flex flex-col gap-1.5"
      :data-parametro="parametro.nome"
    >
      <span
        v-if="parametro.peca !== 'antes'"
        class="text-sm font-medium text-n-slate-12"
      >
        {{ $t(parametro.frase) }}
      </span>
      <ChoiceSelect
        v-if="parametro.peca === 'etapa'"
        :model-value="modelValue?.[parametro.nome] ?? ''"
        :aria-label="$t(parametro.frase)"
        :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
        :groups="escolhas.etapas || []"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <Input
        v-else-if="parametro.peca === 'dias'"
        :model-value="String(modelValue?.[parametro.nome] ?? '')"
        type="number"
        :min="String(minimoDeDias)"
        :max="String(MAXIMO_DE_DIAS)"
        class="w-28"
        :aria-label="$t(parametro.frase)"
        @update:model-value="valor => mudar(parametro.nome, lerDias(valor))"
      />
      <LivreDuracao
        v-else-if="parametro.peca === 'antes'"
        data-antes
        :rotulo="$t(parametro.frase)"
        :model-value="modelValue?.[parametro.nome]"
        :unidades="UNIDADES"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <ChoiceSelect
        v-else-if="parametro.peca === 'frequencia'"
        :model-value="modelValue?.frequencia ?? ''"
        :aria-label="$t(parametro.frase)"
        :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
        :options="frequencias"
        @update:model-value="trocarFrequencia"
      />
      <ChoiceSelect
        v-else-if="parametro.peca === 'dia_da_semana'"
        :model-value="modelValue?.dia_da_semana ?? ''"
        :aria-label="$t(parametro.frase)"
        :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
        :options="diasDaSemana"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <ChoiceSelect
        v-else-if="parametro.peca === 'dia_do_mes'"
        :model-value="modelValue?.dia_do_mes ?? ''"
        :aria-label="$t(parametro.frase)"
        :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
        :options="diasDoMes"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <Input
        v-else-if="parametro.peca === 'data'"
        :model-value="modelValue?.data ?? ''"
        type="date"
        class="w-44"
        :aria-label="$t(parametro.frase)"
        data-gatilho-data
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <LivreSelecao
        v-else-if="parametro.peca === 'selecao'"
        :model-value="modelValue?.selecao || {}"
        :alvo="entrada?.alvo"
        :escolhas="escolhas"
        :opcoes="opcoes"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <LivreMudanca
        v-else-if="parametro.peca === 'mudanca'"
        :model-value="modelValue?.mudanca || {}"
        :campos="escolhas.camposDoCard || []"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <ChoiceSelect
        v-else-if="parametro.peca === 'hora'"
        :model-value="modelValue?.[parametro.nome] ?? ''"
        :aria-label="$t(parametro.frase)"
        :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
        :options="horas"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <ChoiceSelect
        v-else-if="parametro.peca === 'quando'"
        :model-value="modelValue?.[parametro.nome] ?? ''"
        :aria-label="$t(parametro.frase)"
        :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
        :options="quando"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <ChoiceSelect
        v-else-if="parametro.peca === 'repete'"
        :model-value="modelValue?.[parametro.nome] || 'uma_vez'"
        :aria-label="$t(parametro.frase)"
        :options="repete"
        @update:model-value="
          valor => mudar(parametro.nome, valor === 'uma_vez' ? '' : valor)
        "
      />
      <template v-else-if="parametro.peca === 'campo'">
        <ChoiceSelect
          v-if="campos.length"
          :model-value="modelValue?.[parametro.nome] ?? ''"
          :aria-label="$t(parametro.frase)"
          :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
          :options="campos"
          @update:model-value="valor => mudar(parametro.nome, valor)"
        />
        <p
          v-else
          data-sem-campo
          class="px-4 py-3 mb-0 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
        >
          {{ $t('AUTOMACAO_LIVRE.GATILHO_DE_TEMPO.SEM_CAMPO') }}
        </p>
      </template>
      <ChoiceSelect
        v-else-if="parametro.peca === 'etiqueta'"
        data-etiqueta
        :model-value="modelValue?.[parametro.nome] ?? ''"
        :aria-label="$t(parametro.frase)"
        :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
        :options="opcoes.etiquetaPorNome || []"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <template v-else-if="parametro.peca === 'grupo_de_compra'">
        <ChoiceSelect
          data-grupo-de-compra
          :model-value="modelValue?.[parametro.nome] ?? ''"
          :aria-label="$t(parametro.frase)"
          :placeholder="$t('AUTOMACAO_LIVRE.ALTERAR_PAINEL.ESCOLHA')"
          :options="escolhas.gruposDeCompra || []"
          @update:model-value="valor => mudar(parametro.nome, valor)"
        />
        <p
          v-if="quemEntra(parametro.nome)"
          data-quem-entra
          class="m-0 text-sm font-medium text-n-slate-12"
        >
          {{ quemEntra(parametro.nome) }}
        </p>
        <p class="m-0 text-sm text-n-slate-11">
          {{ $t('RELACIONAMENTOS_COMPRAS.GATILHO.AJUDA') }}
        </p>
      </template>
      <ChoiceSelect
        v-else-if="parametro.peca === 'pagina'"
        data-pagina
        :model-value="modelValue?.[parametro.nome] ?? ''"
        :aria-label="$t(parametro.frase)"
        :options="paginas"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
      <ChoiceSelect
        v-else
        :model-value="modelValue?.[parametro.nome] ?? ''"
        :aria-label="$t(parametro.frase)"
        :options="funis"
        @update:model-value="valor => mudar(parametro.nome, valor)"
      />
    </div>

    <div
      v-if="abreConversa"
      class="flex flex-col gap-1.5"
      data-parametro="conversa_nova"
    >
      <label :for="idCaixa" class="text-sm font-medium text-n-slate-12">
        {{ $t('AUTOMACAO_LIVRE.CONVERSA_NOVA.CAIXA') }}
      </label>
      <ChoiceSelect
        :model-value="modelValue?.conversa_nova?.caixa_id ?? ''"
        :trigger-id="idCaixa"
        :aria-label="$t('AUTOMACAO_LIVRE.CONVERSA_NOVA.CAIXA')"
        :options="caixasDaConversa"
        @update:model-value="
          valor =>
            mudar('conversa_nova', valor === '' ? null : { caixa_id: valor })
        "
      />
      <p class="mb-0 text-sm text-n-slate-11">
        {{ $t('AUTOMACAO_LIVRE.CONVERSA_NOVA.AJUDA') }}
      </p>
    </div>

    <div
      v-if="pedeAgendaDeReserva"
      class="flex flex-col gap-1.5"
      data-parametro="agenda_de_reserva"
    >
      <label :for="idAgenda" class="text-sm font-medium text-n-slate-12">
        {{ $t('AUTOMACAO_LIVRE.AGENDA_DE_RESERVA.TITULO') }}
      </label>
      <ChoiceSelect
        :model-value="modelValue?.agenda_de_reserva?.pagina_id ?? ''"
        :trigger-id="idAgenda"
        :aria-label="$t('AUTOMACAO_LIVRE.AGENDA_DE_RESERVA.TITULO')"
        :options="paginasDeReserva"
        @update:model-value="
          valor =>
            mudar(
              'agenda_de_reserva',
              valor === '' ? null : { pagina_id: valor }
            )
        "
      />
      <p class="mb-0 text-sm text-n-slate-11">
        {{ $t('AUTOMACAO_LIVRE.AGENDA_DE_RESERVA.AJUDA') }}
      </p>
    </div>

    <div
      v-if="repetir"
      class="flex flex-col gap-1.5"
      data-parametro="se_repetir"
    >
      <label :for="idRepetir" class="text-sm font-medium text-n-slate-12">
        {{ $t('AUTOMACAO_LIVRE.SE_REPETIR.ROTULO') }}
      </label>
      <ChoiceSelect
        :model-value="modelValue?.se_repetir || 'ignora'"
        :trigger-id="idRepetir"
        :aria-label="$t('AUTOMACAO_LIVRE.SE_REPETIR.ROTULO')"
        :options="opcoesDeRepetir"
        @update:model-value="
          valor => mudar('se_repetir', valor === COMECA_OUTRA ? valor : '')
        "
      />
      <p class="mb-0 text-sm text-n-slate-11">
        {{ $t('AUTOMACAO_LIVRE.SE_REPETIR.AJUDA') }}
      </p>
    </div>

    <p
      v-if="deEtapa"
      data-nao-dispara
      class="px-4 py-3 mb-0 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
    >
      {{ $t('AUTOMACAO_LIVRE.GATILHO_NAO_DISPARA') }}
    </p>
    <p
      v-if="avisoDeTempo"
      data-aviso-tempo
      class="px-4 py-3 mb-0 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
    >
      {{ $t(avisoDeTempo) }}
    </p>
    <div
      v-if="avisoDaLigacao"
      data-aviso-ligacao
      :role="resumoSemChave ? 'status' : undefined"
      :class="
        resumoSemChave
          ? 'flex flex-col gap-3 px-4 py-3 rounded-xl bg-n-amber-3 text-n-amber-12'
          : 'text-n-slate-11'
      "
    >
      <p :id="idAvisoDaLigacao" class="m-0 text-sm">{{ avisoDaLigacao }}</p>
      <Button
        v-if="resumoSemChave && resolveAChave"
        :label="
          foiAtivar
            ? $t('AUTOMACAO_LIVRE.GATILHO_DE_LIGACAO.RESUMO_ABRIR_DE_NOVO')
            : $t('LIGACAO_NO_PAINEL.GRAVACAO.ATIVAR')
        "
        icon="i-lucide-key-round"
        size="sm"
        class="!h-11 self-start"
        data-ativar-resumo
        @click="ativarOResumo"
      />
    </div>
  </div>
</template>
