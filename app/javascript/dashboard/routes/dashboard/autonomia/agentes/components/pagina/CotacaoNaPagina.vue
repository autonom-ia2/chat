<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteBotao from '../AgenteBotao.vue';
import { resumoDoHorario } from '../../utils/horarioDaEquipe';
import { RAMO_DAS_PERGUNTAS, idsLigados } from '../../utils/perguntasDaLia';

// #3518 — "Corretora e equipe" da Lia (agente de cotação): o que a corretora escolheu quando criou a Lia, com
// "Alterar" em cada linha, que abre a gaveta só daquele assunto (GavetaDaCotacao). O mesmo desenho do bloco do
// agente contratado (ContratadoNaPagina), sem o acesso ao portal: a Lia cota pela conexão da conta, na tela Cotação.
// Aparece na página da Lia e na aba Cotação › Agente. `cotacao` é o bloco que o servidor manda
// (`Escolhas.para_a_tela`): nome_corretora, sobre_corretora, comportamento, horario (texto) e horario_equipe (os 7
// dias). A Lia de antes do #3518 tem o horário só em texto: a linha mostra o texto como foi escrito, e "Alterar"
// leva aos dias.
// #3504 PR 4 — a quarta linha, "O que {nome} pergunta": o básico da cotação e quantas a corretora ligou a mais
// (`cotacao.perguntas`); "Alterar" abre a gaveta das perguntas.
const props = defineProps({
  cotacao: { type: Object, default: () => ({}) },
  nome: { type: String, required: true },
  // Sem ela, as linhas ficam sem "Alterar", e o bloco diz a quem pedir (#3574: sempre que o "Alterar" some).
  podeGerenciar: { type: Boolean, default: false },
  // #3704 — a aba Cotação › Agente dá ao bloco o nome do desenho novo ("Como {nome} atende"). Vazio, o de sempre.
  titulo: { type: String, default: '' },
  texto: { type: String, default: '' },
  // #3704 PR 4 — a quem pedir, pelo nome (a aba Cotação › Agente). Vazio, o texto de sempre.
  semPermissao: { type: String, default: '' },
});

const emit = defineEmits(['alterar']);

const { t } = useI18n();
const NS = 'AGENTS.COTACAO.PAGINA';

const dados = computed(() => props.cotacao || {});
const sobre = computed(() => (dados.value.sobre_corretora || '').trim());
const dias = computed(() =>
  resumoDoHorario(t, 'AGENTS.CONTRATADOS.HORARIO', dados.value.horario_equipe)
);
const horarioEmTexto = computed(() => (dados.value.horario || '').trim());
const objetivo = computed(() => dados.value.comportamento === 'objetivo');
const jeito = computed(() =>
  objetivo.value
    ? t('AGENTS.CONTRATADOS.JEITO.OBJETIVO')
    : t('AGENTS.CONTRATADOS.JEITO.CONSULTIVO')
);
const perguntas = computed(
  () => dados.value.perguntas?.[RAMO_DAS_PERGUNTAS] || null
);
const aMais = computed(() => idsLigados(perguntas.value || []).length);
const jeitoTexto = computed(() =>
  objetivo.value
    ? t('AGENTS.CONTRATADOS.JEITO.OBJETIVO_TEXTO')
    : t('AGENTS.CONTRATADOS.JEITO.CONSULTIVO_TEXTO')
);
</script>

<template>
  <section
    data-corretora-e-equipe
    aria-labelledby="corretora-e-equipe-titulo"
    class="flex flex-col gap-1 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
  >
    <h2
      id="corretora-e-equipe-titulo"
      class="m-0 text-lg font-semibold text-n-slate-12"
    >
      {{ titulo || t(`${NS}.TITULO`) }}
    </h2>
    <p class="m-0 text-sm text-n-slate-11">
      {{ texto || t(`${NS}.TEXTO`, { nome }) }}
    </p>
    <p
      v-if="!podeGerenciar"
      data-pedir-alteracao
      class="flex items-center gap-1.5 m-0 text-sm text-n-slate-11"
    >
      <span class="i-lucide-lock size-4 shrink-0" aria-hidden="true" />
      {{ semPermissao || t(`${NS}.SEM_PERMISSAO`) }}
    </p>
    <ul class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak">
      <li
        data-linha-corretora
        class="flex flex-col items-start gap-2 py-3 sm:flex-row sm:items-center sm:justify-between sm:gap-3"
      >
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm text-n-slate-11">
            {{ t(`${NS}.CORRETORA`) }}
          </span>
          <span class="text-base font-medium truncate text-n-slate-12">
            {{ dados.nome_corretora }}
          </span>
          <span
            v-if="sobre"
            data-sobre
            class="text-sm text-n-slate-11 line-clamp-2"
          >
            {{ sobre }}
          </span>
          <span v-else data-sem-sobre class="text-sm text-n-slate-11">
            {{ t(`${NS}.SEM_SOBRE`, { nome }) }}
          </span>
        </span>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar-corretora
          variante="contorno"
          class="shrink-0"
          :aria-label="t(`${NS}.ALTERAR_CORRETORA_ARIA`)"
          @click="emit('alterar', 'corretora')"
        >
          {{ t('AGENTS.CONTRATADOS.PAGINA.ALTERAR') }}
        </AgenteBotao>
      </li>
      <li
        data-jeito-de-atender
        class="flex flex-col items-start gap-2 py-3 sm:flex-row sm:items-center sm:justify-between sm:gap-3"
      >
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm text-n-slate-11">
            {{ t(`${NS}.JEITO`) }}
          </span>
          <span class="text-base font-medium text-n-slate-12">
            {{ jeito }}
          </span>
          <span class="text-sm text-n-slate-11">{{ jeitoTexto }}</span>
        </span>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar-jeito
          variante="contorno"
          class="shrink-0"
          :aria-label="t(`${NS}.ALTERAR_JEITO_ARIA`)"
          @click="emit('alterar', 'jeito')"
        >
          {{ t('AGENTS.CONTRATADOS.PAGINA.ALTERAR') }}
        </AgenteBotao>
      </li>
      <li
        data-horario-da-equipe
        class="flex flex-col items-start gap-2 py-3 sm:flex-row sm:items-center sm:justify-between sm:gap-3"
      >
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm text-n-slate-11">
            {{ t('AGENTS.CONTRATADOS.PAGINA.HORARIO') }}
          </span>
          <template v-if="dias.length">
            <span
              v-for="grupo in dias"
              :key="grupo"
              class="text-base font-medium text-n-slate-12 first-letter:uppercase"
            >
              {{ grupo }}
            </span>
          </template>
          <span
            v-else-if="horarioEmTexto"
            data-horario-em-texto
            class="text-base font-medium text-n-slate-12 first-letter:uppercase"
          >
            {{ horarioEmTexto }}
          </span>
          <template v-else>
            <span
              class="flex items-center gap-1.5 text-base font-medium text-n-slate-12"
            >
              <span
                class="i-lucide-circle-dashed size-4 shrink-0 text-n-amber-11"
                aria-hidden="true"
              />
              {{ t('AGENTS.CONTRATADOS.PAGINA.HORARIO_NAO_INFORMADO') }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t('AGENTS.CONTRATADOS.PAGINA.HORARIO_SEM', { nome }) }}
            </span>
          </template>
          <span class="text-sm text-n-slate-11">
            {{ t(`${NS}.HORARIO_AJUDA`, { nome }) }}
          </span>
        </span>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar-horario
          variante="contorno"
          class="shrink-0"
          :aria-label="t('AGENTS.CONTRATADOS.PAGINA.ALTERAR_HORARIO_ARIA')"
          @click="emit('alterar', 'horario')"
        >
          {{ t('AGENTS.CONTRATADOS.PAGINA.ALTERAR') }}
        </AgenteBotao>
      </li>
      <li
        v-if="perguntas"
        data-perguntas-da-lia
        class="flex flex-col items-start gap-2 py-3 sm:flex-row sm:items-center sm:justify-between sm:gap-3"
      >
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm text-n-slate-11">
            {{ t('AGENTS.COTACAO.PERGUNTAS.LINHA', { nome }) }}
          </span>
          <span data-a-mais class="text-base font-medium text-n-slate-12">
            {{
              aMais
                ? t('AGENTS.COTACAO.PERGUNTAS.RESUMO', { n: aMais }, aMais)
                : t('AGENTS.COTACAO.PERGUNTAS.SO_O_BASICO')
            }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{ t('AGENTS.COTACAO.PERGUNTAS.BASICO') }}
          </span>
          <span
            v-if="podeGerenciar && !aMais"
            data-dica-da-acao
            class="text-sm text-n-slate-11"
          >
            {{ t('AGENTS.COTACAO.PERGUNTAS.CONVITE') }}
          </span>
        </span>
        <AgenteBotao
          v-if="podeGerenciar"
          data-alterar-perguntas
          variante="contorno"
          class="shrink-0"
          :aria-label="t('AGENTS.COTACAO.PERGUNTAS.ALTERAR_ARIA', { nome })"
          @click="emit('alterar', 'perguntas')"
        >
          {{ t('AGENTS.CONTRATADOS.PAGINA.ALTERAR') }}
        </AgenteBotao>
      </li>
    </ul>
  </section>
</template>
