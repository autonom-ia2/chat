<script setup>
// #3669 (esboço 03) — "Horário da equipe": a chave do horário (salva na hora), os dias pelo HorarioDoCanal de sempre
// (DiaDoHorario, horas no ChoiceSelect) e o botão "Salvar horário". Embaixo, o que o horário muda: a frase do agente de IA
// sai do "Quando atende" dele, e a mensagem de fora do horário segue este horário.
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import DiaDoHorario from '../../components/DiaDoHorario.vue';
import {
  diaValido,
  diasDaCaixa,
  paraWorkingHours,
} from '../../components/horarioDoCanal';
import ChaveLigaDesliga from './ChaveLigaDesliga.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import ErroAoSalvar from './ErroAoSalvar.vue';
import { copiarHorario, diaModelo, diasParaCopiar } from './mensagensDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
  fuso: { type: String, default: '' },
  podeMudarFuso: { type: Boolean, default: false },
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

const dias = ref(diasDaCaixa(props.caixa));
const gravados = computed(() =>
  JSON.stringify(paraWorkingHours(diasDaCaixa(props.caixa)))
);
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
const salvandoChave = ref(false);
const salvandoDias = ref(false);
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

const alternar = async novo => {
  salvandoChave.value = true;
  // Ligar grava também os dias da tela: o horário que a pessoa vê é o que passa a valer.
  const campos = novo
    ? {
        working_hours_enabled: true,
        working_hours: paraWorkingHours(dias.value),
      }
    : { working_hours_enabled: false };
  await props.salvar(campos, {
    onde: 'horario',
    desfazer: novo
      ? {
          working_hours_enabled: false,
          working_hours: JSON.parse(gravados.value),
        }
      : { working_hours_enabled: true },
    texto: novo ? 'LIGOU_HORARIO' : 'DESLIGOU_HORARIO',
  });
  salvandoChave.value = false;
};

const salvarDias = async () => {
  if (temErro.value || nenhumDia.value) return;
  salvandoDias.value = true;
  await props.salvar(
    { working_hours: paraWorkingHours(dias.value) },
    {
      onde: 'dias',
      desfazer: { working_hours: JSON.parse(gravados.value) },
      texto: 'SALVOU_DIAS',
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
// "Ir até o horário" (da mensagem de fora do horário): leva a pessoa à chave, com os dias à vista, em vez de ligar
// às cegas.
const secao = ref(null);
const focarChave = () => {
  const chave = secao.value?.querySelector('[data-chave-do-horario]');
  chave?.scrollIntoView({ behavior: 'smooth', block: 'center' });
  chave?.focus({ preventScroll: true });
};
defineExpose({ focarChave });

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
    class="flex flex-col gap-5 p-6 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    :aria-labelledby="idDoTitulo"
    data-cartao-do-horario
  >
    <div class="flex flex-wrap items-start justify-between gap-x-6 gap-y-3">
      <div class="flex flex-col min-w-0 gap-1">
        <h3 :id="idDoTitulo" class="m-0 text-lg font-semibold text-n-slate-12">
          {{ $t(`${NS}.TITULO`) }}
        </h3>
        <p class="m-0 text-sm text-n-slate-11" data-fuso>
          {{ fuso ? $t(`${NS}.FUSO`, { fuso }) : $t(`${NS}.FUSO_SEM_NOME`) }}
          <router-link
            v-if="podeMudarFuso"
            data-mudar-fuso
            :to="{ name: 'general_settings_index' }"
            class="inline-flex items-center font-semibold underline rounded-md min-h-11 md:min-h-0 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          >
            {{ $t(`${NS}.MUDAR_FUSO`) }}
          </router-link>
        </p>
      </div>
      <div class="flex items-center gap-2">
        <span class="text-sm font-medium text-n-slate-12" aria-hidden="true">
          {{ $t(`${NS}.LIGAR`) }}
        </span>
        <ChaveLigaDesliga
          data-chave-do-horario
          :ligada="ligado"
          :rotulo="$t(`${NS}.LIGAR`)"
          :travada="
            !podeMudar || salvandoChave || (!ligado && (temErro || nenhumDia))
          "
          :ocupada="salvandoChave"
          @alternar="alternar"
        />
      </div>
    </div>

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

    <template v-if="!ligado">
      <p
        class="flex items-start gap-2 p-4 m-0 text-sm rounded-xl bg-n-slate-2 dark:bg-n-alpha-2 text-n-slate-12"
        data-sem-horario
      >
        <span
          class="i-lucide-info size-4 mt-0.5 shrink-0 text-n-slate-11"
          aria-hidden="true"
        />
        {{ $t(`${NS}.SEM_HORARIO`) }}
      </p>
      <p class="m-0 text-sm font-medium text-n-slate-12" data-se-ligar>
        {{ $t(`${NS}.SE_LIGAR`) }}
      </p>
    </template>
    <div
      class="flex flex-col divide-y divide-n-weak rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-dias
    >
      <DiaDoHorario
        v-for="{ dia, indice } in diasNaTela"
        :key="dia.dia"
        :model-value="dia"
        :desabilitado="!podeMudar"
        @update:model-value="mudarDia(indice, $event)"
      />
    </div>
    <p
      v-if="nenhumDia"
      class="m-0 text-sm text-n-amber-11"
      role="status"
      data-nenhum-dia
    >
      {{ ligado ? $t(`${NS}.NENHUM_DIA`) : $t(`${NS}.NENHUM_DIA_DESLIGADO`) }}
    </p>
    <div v-if="podeMudar" class="flex flex-wrap items-center gap-x-4 gap-y-2">
      <NextButton
        data-salvar-dias
        :label="$t(`${NS}.SALVAR`)"
        :is-loading="salvandoDias"
        :disabled="temErro || nenhumDia || !mudou"
        class="min-h-11"
        @click="salvarDias"
      />
      <button
        v-if="podeCopiar"
        type="button"
        data-copiar
        class="inline-flex items-center px-1 text-sm font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="dias = copiarHorario(dias)"
      >
        {{ $t(`${NS}.COPIAR`, { dia: nomeDoModelo }) }}
      </button>
      <span
        v-if="mudou && !temErro && !nenhumDia"
        class="text-sm text-n-slate-11"
        data-falta-salvar
      >
        {{ $t(`${NS}.FALTA_SALVAR`) }}
      </span>
    </div>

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
      v-if="fraseDoAgente || ligado"
      class="m-0 text-sm text-n-slate-11"
      data-frase-do-horario
    >
      <template v-if="fraseDoAgente">{{ fraseDoAgente }}</template>
      <template v-if="ligado">{{ $t(`${NS}.VALE_PARA`) }}</template>
    </p>
  </section>
</template>
