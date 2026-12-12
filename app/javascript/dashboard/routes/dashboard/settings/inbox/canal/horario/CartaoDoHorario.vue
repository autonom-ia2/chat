<script setup>
// #3669 (régua nova) — "Horário da equipe": abre com a resposta ("Seg a Sáb, 9h às 18h · Domingo fechado") e os
// atalhos (Comercial, Todos os dias, 24 horas), que salvam na hora com "Salvo · Desfazer". O quarto, Personalizar, é
// a porta de "Ajustar por dia": abre ali embaixo, recolhido até então, cada dia (DiaDoHorario, horas no ChoiceSelect)
// e o botão de salvar. "24 horas" é o canal sem horário (working_hours_enabled desligado): os dias ficam guardados.
import {
  computed,
  nextTick,
  onMounted,
  onUnmounted,
  ref,
  useId,
  watch,
} from 'vue';
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import DiaDoHorario from '../../components/DiaDoHorario.vue';
import {
  diaValido,
  diasDaCaixa,
  paraWorkingHours,
} from '../../components/horarioDoCanal';
import SalvoDesfazer from './SalvoDesfazer.vue';
import ErroAoSalvar from './ErroAoSalvar.vue';
import DialogoDaCasa from 'dashboard/routes/dashboard/settings/funcoesDaEquipe/guiada/DialogoDaCasa.vue';
import {
  ATALHO,
  atalhoDoHorario,
  copiarHorario,
  diaModelo,
  diasDoAtalho,
  diasParaCopiar,
  gruposDoHorario,
  horaCurta,
} from './mensagensDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
  fuso: { type: String, default: '' },
  podeMudarFuso: { type: Boolean, default: false },
  // Sem o horário único, quem só vê lê aqui o horário de sempre (#3790): o fuso é o do canal, não o da conta.
  fusoDoCanal: { type: Boolean, default: false },
  // { chave: 'SEMPRE' | 'NO_HORARIO' | 'FORA_DO_HORARIO', nome } ou null (sem agente de IA da plataforma).
  agente: { type: Object, default: null },
  // salvar(campos, { onde, desfazer, texto }) → Promise<boolean>
  salvar: { type: Function, required: true },
  salvo: { type: Object, default: null },
  erro: { type: Object, default: null },
  desfazendo: { type: Boolean, default: false },
});

const emit = defineEmits(['desfazer', 'tentar']);

const { t } = useI18n();
const NS = 'HORARIO_DO_CANAL.PARTE.HORARIO';
const idDoTitulo = useId();
const idDosDias = useId();

const gravadosDias = computed(() => diasDaCaixa(props.caixa));
const gravados = computed(() =>
  JSON.stringify(paraWorkingHours(gravadosDias.value))
);
const dias = ref(diasDaCaixa(props.caixa));
const mudou = computed(
  () => JSON.stringify(paraWorkingHours(dias.value)) !== gravados.value
);
// O que veio do servidor (salvar, desfazer, outra aba) substitui os dias só quando a pessoa não estava no meio de uma
// mudança: o que ela mexeu e ainda não salvou continua na tela.
watch(gravados, (novo, antigo) => {
  if (JSON.stringify(paraWorkingHours(dias.value)) === antigo) {
    dias.value = diasDaCaixa(props.caixa);
  }
});

const ligado = computed(() => Boolean(props.caixa?.working_hours_enabled));

// A resposta do cartão, do que está gravado: "Seg a Sáb, 9h às 18h · Domingo fechado".
/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const curto = n => t(`${NS}.DIA_CURTO.D${n}`);
const nomeDosDias = numeros => {
  if (numeros.length === 1) return t(`${NS}.DIA_LONGO.D${numeros[0]}`);
  if (numeros.length === 2) {
    return t(`${NS}.RESUMO.E`, { a: curto(numeros[0]), b: curto(numeros[1]) });
  }
  return t(`${NS}.RESUMO.ATE`, {
    de: curto(numeros[0]),
    ate: curto(numeros[numeros.length - 1]),
  });
};
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */
const horasDoGrupo = ({ jeito, modelo }) =>
  jeito === 'dia-todo'
    ? t(`${NS}.RESUMO.DIA_TODO`)
    : t(`${NS}.RESUMO.HORAS`, {
        abre: horaCurta(modelo.abre),
        fecha: horaCurta(modelo.fecha),
      });
// Uma lista de grupos: no computador, numa linha com "·"; no celular, um grupo por linha (o "·" some da vista, não do
// leitor de tela).
const resumo = computed(() => {
  if (!ligado.value) return [t(`${NS}.RESUMO.QUALQUER_HORA`)];
  const grupos = gruposDoHorario(gravadosDias.value);
  if (grupos.length === 1) {
    const [unico] = grupos;
    if (unico.jeito === 'fechado') return [t(`${NS}.RESUMO.NENHUM`)];
    if (unico.jeito === 'dia-todo') return [t(`${NS}.RESUMO.QUALQUER_HORA`)];
    return [t(`${NS}.RESUMO.TODOS`, { horas: horasDoGrupo(unico) })];
  }
  return grupos.map(grupo => {
    const nome = nomeDosDias(grupo.dias);
    if (grupo.jeito !== 'fechado') {
      return t(`${NS}.RESUMO.GRUPO`, {
        dias: nome,
        horas: horasDoGrupo(grupo),
      });
    }
    return grupo.dias.length === 1
      ? t(`${NS}.RESUMO.FECHADO`, { dias: nome })
      : t(`${NS}.RESUMO.FECHADOS`, { dias: nome });
  });
});

// Os atalhos: o marcado é o que descreve o horário gravado. A dica diz o que o toque grava, com as horas
// ("Seg a Sex, 9h às 18h"): as do primeiro dia aberto, como em diasDoAtalho.
const atual = computed(() => atalhoDoHorario(gravadosDias.value, ligado.value));
const horasDoAtalho = atalho => {
  const dia = diasDoAtalho(gravadosDias.value, atalho).find(d => d.ligado);
  return t(`${NS}.RESUMO.HORAS`, {
    abre: horaCurta(dia.abre),
    fecha: horaCurta(dia.fecha),
  });
};
const atalhos = computed(() => [
  {
    valor: ATALHO.COMERCIAL,
    rotulo: t(`${NS}.ATALHO.COMERCIAL`),
    dica: t(`${NS}.ATALHO.COMERCIAL_DICA`),
    horas: horasDoAtalho(ATALHO.COMERCIAL),
  },
  {
    valor: ATALHO.TODOS,
    rotulo: t(`${NS}.ATALHO.TODOS`),
    dica: t(`${NS}.ATALHO.TODOS_DICA`),
    horas: horasDoAtalho(ATALHO.TODOS),
  },
  {
    valor: ATALHO.H24,
    rotulo: t(`${NS}.ATALHO.H24`),
    dica: t(`${NS}.ATALHO.H24_DICA`),
  },
]);
const salvandoAtalho = ref(null);
const salvandoDias = ref(false);
// Um pedido de cada vez: atalho e dias não se atropelam (o último a chegar ganharia).
const ocupado = computed(() =>
  Boolean(salvandoAtalho.value || salvandoDias.value)
);
const naoSalvo = computed(() => props.podeMudar && mudou.value);

// "Ajustar por dia": recolhido; abre e fecha pelo Personalizar.
const aberto = ref(false);
const blocoDosDias = ref(null);
const abrirDias = async () => {
  aberto.value = true;
  await nextTick();
  blocoDosDias.value?.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  blocoDosDias.value?.querySelector('input, button')?.focus({
    preventScroll: true,
  });
};

const alternarDias = () => {
  if (aberto.value) aberto.value = false;
  else abrirDias();
};

// Comercial e Todos os dias trocam os dias da grade: com dias mudados e não salvos, pergunta antes ("24 horas" não
// mexe nos dias, então não pergunta).
const confirmarAtalho = ref(null);
const atalhoPendente = ref(null);
const nomeDoPendente = computed(
  () => atalhos.value.find(a => a.valor === atalhoPendente.value)?.rotulo || ''
);
const escolher = async (atalho, { confirmado = false } = {}) => {
  // "24 horas" com o horário ligado (os 7 dias o dia todo) ainda grava o canal sem horário.
  const jaVale =
    atalho === atual.value && !(atalho === ATALHO.H24 && ligado.value);
  if (jaVale || ocupado.value) return;
  if (!confirmado && atalho !== ATALHO.H24 && naoSalvo.value) {
    atalhoPendente.value = atalho;
    confirmarAtalho.value?.abrir();
    return;
  }
  salvandoAtalho.value = atalho;
  if (atalho === ATALHO.H24) {
    await props.salvar(
      { working_hours_enabled: false },
      {
        onde: 'horario',
        desfazer: { working_hours_enabled: true },
        texto: 'DESLIGOU_HORARIO',
      }
    );
  } else {
    const novos = diasDoAtalho(gravadosDias.value, atalho);
    await props.salvar(
      {
        working_hours_enabled: true,
        working_hours: paraWorkingHours(novos),
      },
      {
        onde: 'horario',
        desfazer: {
          working_hours_enabled: ligado.value,
          working_hours: JSON.parse(gravados.value),
        },
        texto: atalho === ATALHO.TODOS ? 'ATALHO_TODOS' : 'ATALHO_COMERCIAL',
        // Gravou (agora ou no "Tentar de novo"): os dias da grade passam a ser os do atalho. Não gravou: a grade fica
        // como estava.
        aoSalvar: () => {
          dias.value = novos;
        },
      }
    );
  }
  salvandoAtalho.value = null;
};

// Na tela, a semana começa na segunda, como a pessoa pensa o horário (esboço 03); o servidor guarda do domingo.
const diasNaTela = computed(() =>
  dias.value
    .map((dia, indice) => ({ dia, indice }))
    .sort((a, b) => ((a.dia.dia + 6) % 7) - ((b.dia.dia + 6) % 7))
);
const temErro = computed(() => dias.value.some(dia => !diaValido(dia)));
const nenhumDia = computed(() => !dias.value.some(dia => dia.ligado));

const modelo = computed(() => diaModelo(dias.value));
const podeCopiar = computed(() => diasParaCopiar(dias.value).length > 0);
const nomeDoModelo = computed(() =>
  modelo.value
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.DIA_MODELO.D${modelo.value.dia}`)
    : ''
);

const mudarDia = (indice, dia) => {
  dias.value = dias.value.map((item, i) => (i === indice ? dia : item));
};

// Salvar os dias também liga o horário: com "24 horas" escolhido, é "Usar este horário".
const salvarDias = async () => {
  if (temErro.value || nenhumDia.value || ocupado.value) return;
  salvandoDias.value = true;
  await props.salvar(
    {
      working_hours_enabled: true,
      working_hours: paraWorkingHours(dias.value),
    },
    {
      onde: 'dias',
      desfazer: {
        working_hours_enabled: ligado.value,
        working_hours: JSON.parse(gravados.value),
      },
      texto: ligado.value ? 'SALVOU_DIAS' : 'LIGOU_HORARIO',
      tipo: 'texto',
    }
  );
  salvandoDias.value = false;
};

const fraseDoAgente = computed(() =>
  props.agente
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.AGENTE.${props.agente.chave}`, { nome: props.agente.nome })
    : ''
);
const frase = computed(() =>
  [fraseDoAgente.value, ligado.value ? t(`${NS}.VALE_PARA`) : '']
    .filter(Boolean)
    .join(' ')
);

const usarAtalhoPendente = () => {
  const atalho = atalhoPendente.value;
  atalhoPendente.value = null;
  if (atalho) escolher(atalho, { confirmado: true });
};
// No celular, com algo mudado (ou com os dias abertos em "24 horas", onde o botão é "Usar este horário"), o botão
// fica preso no pé da área que rola. `-bottom-8` desconta o `py-8` da área de
// Configurações, que senão deixa a barra 32 px acima da borda; abaixo dela fica a faixa do botão do menu
// (`max-md:pb-20` do layout). `z-30` passa por cima do visto dos dias (Checkbox, z-20) e fica abaixo do botão do menu
// (z-40).
const barraPresa = computed(
  () => naoSalvo.value || (props.podeMudar && aberto.value && !ligado.value)
);

// "Escolher um horário" (da mensagem de fora do horário): leva a pessoa ao cartão, com os atalhos à vista, e acende o
// cartão por 2 s para ela saber onde olhar.
const secao = ref(null);
const destacado = ref(false);
let apagarDestaque = null;
const irAoCartao = () => {
  secao.value?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  secao.value?.querySelector('h3')?.focus({ preventScroll: true });
  destacado.value = true;
  clearTimeout(apagarDestaque);
  apagarDestaque = setTimeout(() => {
    destacado.value = false;
  }, 2000);
};
defineExpose({ irAoCartao });

// Sair com dias mudados e não salvos pergunta antes (outra parte do canal ou outra tela); fechar a aba também.
const guarda = ref(null);
let responderGuarda = null;
const perguntarAntesDeSair = () => {
  if (!naoSalvo.value) return true;
  // Uma navegação nova com o diálogo aberto (o voltar do navegador) cancela a anterior: nenhuma fica pendurada.
  responderGuarda?.(false);
  guarda.value?.abrir();
  return new Promise(resolve => {
    responderGuarda = resolve;
  });
};
const responder = sair => {
  responderGuarda?.(sair);
  responderGuarda = null;
};
// "Ficar e salvar" cumpre o que diz: fica na tela, abre os dias e salva.
const ficarESalvar = () => {
  responder(false);
  aberto.value = true;
  salvarDias();
};
onBeforeRouteLeave(perguntarAntesDeSair);
// Mesma parte do mesmo canal (só a consulta mudou) não pergunta; outra parte ou outro canal, sim.
onBeforeRouteUpdate((para, de) =>
  para.path === de.path ? true : perguntarAntesDeSair()
);
const avisarAoFechar = evento => {
  if (!naoSalvo.value) return;
  evento.preventDefault();
  evento.returnValue = '';
};
onMounted(() => window.addEventListener('beforeunload', avisarAoFechar));
onUnmounted(() => {
  window.removeEventListener('beforeunload', avisarAoFechar);
  responder(false);
  clearTimeout(apagarDestaque);
});

const meuSalvo = computed(() =>
  ['horario', 'dias'].includes(props.salvo?.onde) ? props.salvo : null
);
const meuErro = computed(() =>
  ['horario', 'dias'].includes(props.erro?.onde) ? props.erro : null
);
</script>

<template>
  <section
    ref="secao"
    class="flex flex-col gap-6 p-6 transition-shadow shadow-sm md:p-8 rounded-2xl bg-n-solid-1 ring-inset scroll-mt-4"
    :class="
      destacado
        ? 'ring-2 ring-n-blue-8'
        : 'ring-1 ring-n-weak dark:ring-n-slate-6'
    "
    :aria-labelledby="idDoTitulo"
    data-cartao-do-horario
  >
    <header class="flex items-start gap-4">
      <span
        class="items-center justify-center hidden rounded-xl size-12 shrink-0 bg-n-blue-3 text-n-blue-11 md:flex"
        aria-hidden="true"
      >
        <span class="i-lucide-clock size-6" />
      </span>
      <div class="flex flex-col min-w-0 gap-1">
        <h3
          :id="idDoTitulo"
          tabindex="-1"
          class="m-0 text-sm font-semibold text-n-slate-11 focus:outline-none"
        >
          {{ $t(`${NS}.TITULO`) }}
        </h3>
        <p
          class="m-0 text-xl font-semibold leading-snug md:text-2xl text-n-slate-12"
          aria-live="polite"
          data-resumo-do-horario
        >
          <template v-for="(grupo, i) in resumo" :key="i">
            <span v-if="i" class="max-md:sr-only">{{
              $t(`${NS}.SEPARADOR`)
            }}</span>
            <span class="block md:inline">{{ grupo }}</span>
          </template>
        </p>
        <p
          class="flex flex-wrap items-center m-0 text-sm gap-x-1.5 text-n-slate-11"
          data-fuso
        >
          <span class="inline-flex items-center gap-1.5">
            <span class="i-lucide-globe size-3.5 shrink-0" aria-hidden="true" />
            {{
              fusoDoCanal
                ? $t(`${NS}.FUSO_DO_CANAL`, { fuso })
                : fuso
                  ? $t(`${NS}.FUSO`, { fuso })
                  : $t(`${NS}.FUSO_SEM_NOME`)
            }}
          </span>
          <template v-if="podeMudarFuso">
            <span class="max-md:hidden" aria-hidden="true">{{
              $t(`${NS}.SEPARADOR`)
            }}</span>
            <router-link
              data-mudar-fuso
              :to="{ name: 'general_settings_index' }"
              class="inline-flex items-center py-3 -my-3 font-semibold underline rounded-md underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            >
              {{ $t(`${NS}.MUDAR_FUSO`) }}
            </router-link>
          </template>
        </p>
      </div>
    </header>

    <ErroAoSalvar
      v-if="meuErro?.onde === 'horario'"
      :caixa="caixa"
      tipo="chave"
      :tentando="meuErro.tentando"
      @tentar="emit('tentar')"
    />
    <SalvoDesfazer
      v-else-if="meuSalvo?.onde === 'horario'"
      :texto="$t(`HORARIO_DO_CANAL.PARTE.SALVO.${meuSalvo.texto}`)"
      :desfazendo="desfazendo"
      :pode-desfazer="Boolean(meuSalvo.desfazer)"
      @desfazer="emit('desfazer')"
    />

    <!-- Quem só vê lê o resumo acima: os atalhos são escolhas, e travados só ocupariam a vez da resposta (#3790). -->
    <div
      v-if="podeMudar"
      role="group"
      :aria-label="$t(`${NS}.ATALHO.ROTULO`)"
      class="grid grid-cols-2 gap-3 lg:grid-cols-4"
      data-atalhos
    >
      <button
        v-for="atalho in atalhos"
        :key="atalho.valor"
        type="button"
        :data-atalho="atalho.valor"
        :aria-pressed="atual === atalho.valor"
        :aria-busy="salvandoAtalho === atalho.valor"
        :disabled="!podeMudar || ocupado"
        class="relative flex flex-col items-start gap-0.5 px-4 py-3 text-left transition-colors rounded-xl min-h-16 ring-inset focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 disabled:cursor-default"
        :class="
          atual === atalho.valor
            ? 'ring-2 ring-n-blue-8 bg-n-blue-2 dark:bg-n-blue-3'
            : 'ring-1 ring-n-weak dark:ring-n-slate-6 enabled:hover:bg-n-slate-2 dark:enabled:hover:bg-n-alpha-2'
        "
        @click="escolher(atalho.valor)"
      >
        <span
          class="flex items-center gap-1.5 text-sm font-semibold"
          :class="atual === atalho.valor ? 'text-n-blue-11' : 'text-n-slate-12'"
        >
          {{ atalho.rotulo }}
          <span
            v-if="salvandoAtalho === atalho.valor"
            class="i-lucide-loader-circle size-4 animate-spin"
            aria-hidden="true"
          />
          <span
            v-else-if="atual === atalho.valor"
            class="i-lucide-check size-4"
            aria-hidden="true"
          />
        </span>
        <span class="text-xs text-n-slate-11">
          {{ atalho.dica }}
          <span v-if="atalho.horas" class="block">{{ atalho.horas }}</span>
        </span>
      </button>
      <!-- Personalizar: não grava nada, abre os dias ("Ajustar por dia"). Marcado quando o horário gravado é outro. -->
      <button
        type="button"
        :data-atalho="ATALHO.PERSONALIZAR"
        data-ajustar-por-dia
        :aria-expanded="aberto"
        :aria-controls="idDosDias"
        :disabled="!podeMudar && !aberto && atual !== ATALHO.PERSONALIZAR"
        class="relative flex flex-col items-start gap-0.5 px-4 py-3 text-left transition-colors rounded-xl min-h-16 ring-inset focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 disabled:cursor-default"
        :class="
          atual === ATALHO.PERSONALIZAR
            ? 'ring-2 ring-n-blue-8 bg-n-blue-2 dark:bg-n-blue-3'
            : aberto
              ? 'ring-1 ring-n-slate-8 enabled:hover:bg-n-slate-2 dark:enabled:hover:bg-n-alpha-2'
              : 'ring-1 ring-n-weak dark:ring-n-slate-6 enabled:hover:bg-n-slate-2 dark:enabled:hover:bg-n-alpha-2'
        "
        @click="alternarDias"
      >
        <span
          class="flex items-center w-full gap-1.5 text-sm font-semibold"
          :class="
            atual === ATALHO.PERSONALIZAR ? 'text-n-blue-11' : 'text-n-slate-12'
          "
        >
          {{ $t(`${NS}.ATALHO.PERSONALIZAR`) }}
          <template v-if="atual === ATALHO.PERSONALIZAR">
            <span class="i-lucide-check size-4" aria-hidden="true" />
            <span class="sr-only">{{ $t(`${NS}.ATALHO.ATUAL`) }}</span>
          </template>
          <span
            class="ms-auto transition-transform i-lucide-chevron-down size-4"
            :class="aberto ? 'rotate-180' : ''"
            aria-hidden="true"
          />
        </span>
        <span class="text-xs text-n-slate-11">
          {{ $t(`${NS}.AJUSTAR`) }}
          <span
            v-if="!aberto && naoSalvo"
            class="text-n-amber-11"
            data-falta-salvar-fechado
          >
            {{ $t(`${NS}.FALTA_SALVAR_CURTO`) }}
          </span>
        </span>
      </button>
    </div>

    <div v-show="aberto" class="flex flex-col gap-4">
      <div
        :id="idDosDias"
        ref="blocoDosDias"
        class="flex flex-col gap-4"
        data-bloco-dos-dias
      >
        <p v-if="!ligado" class="m-0 text-sm text-n-slate-11" data-se-ligar>
          {{ $t(`${NS}.SE_LIGAR`) }}
        </p>
        <div
          class="flex flex-col divide-y divide-n-weak rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
          data-dias
        >
          <DiaDoHorario
            v-for="{ dia, indice } in diasNaTela"
            :key="dia.dia"
            :model-value="dia"
            :mostrar-total="false"
            :desabilitado="!podeMudar || Boolean(salvandoAtalho)"
            @update:model-value="mudarDia(indice, $event)"
          />
        </div>
        <p
          v-if="nenhumDia"
          class="m-0 text-sm text-n-amber-11"
          role="status"
          data-nenhum-dia
        >
          {{ $t(`${NS}.NENHUM_DIA`) }}
        </p>
        <div
          v-if="podeMudar"
          class="flex flex-wrap items-center gap-x-4 gap-y-2"
          :class="
            barraPresa
              ? 'max-md:sticky max-md:-bottom-8 max-md:z-30 max-md:-mx-6 max-md:px-6 max-md:py-3 max-md:border-t max-md:border-n-weak max-md:bg-n-solid-1'
              : ''
          "
          data-barra-de-salvar
        >
          <NextButton
            data-salvar-dias
            :label="ligado ? $t(`${NS}.SALVAR`) : $t(`${NS}.LIGAR_COM_ESTE`)"
            :is-loading="salvandoDias"
            :disabled="
              temErro ||
              nenhumDia ||
              (ligado && !mudou) ||
              Boolean(salvandoAtalho)
            "
            class="min-h-11"
            @click="salvarDias"
          />
          <button
            v-if="podeCopiar"
            type="button"
            data-copiar
            :class="barraPresa ? 'max-md:hidden' : ''"
            class="inline-flex items-center px-1 text-sm font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="dias = copiarHorario(dias)"
          >
            {{ $t(`${NS}.COPIAR`, { dia: nomeDoModelo }) }}
          </button>
          <span
            v-if="barraPresa && !temErro && !nenhumDia"
            class="text-sm text-n-slate-11"
            data-falta-salvar
          >
            {{ ligado ? $t(`${NS}.FALTA_SALVAR`) : $t(`${NS}.FALTA_LIGAR`) }}
          </span>
        </div>
      </div>
    </div>

    <!-- Fora do bloco que recolhe: fechar os dias não esconde o erro (nem o "Tentar de novo") do salvar. -->
    <ErroAoSalvar
      v-if="meuErro?.onde === 'dias'"
      :caixa="caixa"
      :tentando="meuErro.tentando"
      @tentar="emit('tentar')"
    />
    <SalvoDesfazer
      v-else-if="meuSalvo?.onde === 'dias'"
      :texto="$t(`HORARIO_DO_CANAL.PARTE.SALVO.${meuSalvo.texto}`)"
      :desfazendo="desfazendo"
      :pode-desfazer="Boolean(meuSalvo.desfazer)"
      @desfazer="emit('desfazer')"
    />

    <p
      v-if="frase"
      class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
      data-frase-do-horario
    >
      <span
        :class="agente ? 'i-lucide-sparkles' : 'i-lucide-info'"
        class="size-4 mt-0.5 shrink-0"
        aria-hidden="true"
      />
      {{ frase }}
    </p>

    <DialogoDaCasa
      ref="guarda"
      tipo="destrutivo"
      icone="i-lucide-clock"
      :titulo="$t(`${NS}.SAIR.TITULO`)"
      :texto="$t(`${NS}.SAIR.TEXTO`)"
      :seguro="$t(`${NS}.SAIR.FICAR`)"
      :acao="$t(`${NS}.SAIR.SAIR`)"
      seguro-principal
      @seguro="ficarESalvar"
      @acao="responder(true)"
    />
    <DialogoDaCasa
      ref="confirmarAtalho"
      tipo="destrutivo"
      icone="i-lucide-clock"
      :titulo="$t(`${NS}.TROCAR.TITULO`)"
      :texto="$t(`${NS}.TROCAR.TEXTO`, { atalho: nomeDoPendente })"
      :seguro="$t(`${NS}.TROCAR.FICAR`)"
      :acao="$t(`${NS}.TROCAR.USAR`, { atalho: nomeDoPendente })"
      seguro-principal
      @seguro="atalhoPendente = null"
      @acao="usarAtalhoPendente"
    />
  </section>
</template>
