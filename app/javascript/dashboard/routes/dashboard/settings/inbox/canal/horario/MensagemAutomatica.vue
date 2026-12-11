<script setup>
// #3669 (esboço 03) — uma mensagem que o canal manda sozinho: o nome, quando ela vai, a chave (salva na hora) e o balão
// como o cliente vê. "Editar a mensagem" abre o texto ali mesmo, com o balão mudando junto; o texto salva no botão.
// Slots: `balao` (o que vem no balão depois do texto: carinhas, link, botão), `edicao` (campos a mais ao editar),
// `aviso` (o que vem logo abaixo da linha: chave travada e por quê, erro ao salvar), `depois` (o que vem depois do
// balão, como o aviso da Meta).
import { computed, nextTick, ref, useId, watch } from 'vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import ChaveLigaDesliga from './ChaveLigaDesliga.vue';

const props = defineProps({
  titulo: { type: String, required: true },
  descricao: { type: String, required: true },
  ligada: { type: Boolean, required: true },
  // O texto gravado; vazio mostra o padrão, que é o que vai quando a chave liga sem texto.
  texto: { type: String, default: '' },
  padrao: { type: String, required: true },
  podeMudar: { type: Boolean, default: true },
  // A chave não pode ligar agora (o porquê e o caminho vêm no slot `aviso`).
  chaveTravada: { type: Boolean, default: false },
  salvandoChave: { type: Boolean, default: false },
  // O texto só muda com a mensagem ligada (a de fora do horário: salvar texto nela é o mesmo que ligar).
  soEditaLigada: { type: Boolean, default: false },
  maximo: { type: Number, default: 1000 },
  // Salva o texto; devolve true quando deu certo (o editor fecha) e false quando não deu (o texto fica na tela).
  salvarTexto: { type: Function, required: true },
});

const emit = defineEmits(['alternar', 'editando']);

const idDaDescricao = useId();
const idDoTexto = useId();
const editando = ref(false);
const rascunho = ref('');
const salvando = ref(false);
const botaoEditar = ref(null);

// Ao fechar a edição (salvou ou cancelou), o foco volta para "Editar a mensagem".
const fechar = async () => {
  editando.value = false;
  await nextTick();
  botaoEditar.value?.focus();
};

watch(editando, valor => emit('editando', valor));

const noBalao = computed(() => {
  const atual = editando.value ? rascunho.value : props.texto;
  return atual.trim() ? atual : props.padrao;
});
const vazio = computed(() => !rascunho.value.trim());

const abrir = () => {
  rascunho.value = props.texto || props.padrao;
  editando.value = true;
};
defineExpose({ abrir });

const salvar = async () => {
  if (vazio.value) return;
  salvando.value = true;
  const deu = await props.salvarTexto(rascunho.value.trim());
  salvando.value = false;
  if (deu) fechar();
};
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex items-start justify-between gap-4">
      <div class="flex flex-col min-w-0 gap-0.5">
        <h4 class="m-0 text-base font-semibold text-n-slate-12">
          {{ titulo }}
        </h4>
        <p :id="idDaDescricao" class="m-0 text-sm text-n-slate-11">
          {{ descricao }}
        </p>
      </div>
      <ChaveLigaDesliga
        :ligada="ligada"
        :rotulo="titulo"
        :descrita-por="idDaDescricao"
        :travada="!podeMudar || chaveTravada || salvandoChave"
        :ocupada="salvandoChave"
        @alternar="emit('alternar', $event)"
      />
    </div>

    <slot name="aviso" />

    <div
      class="flex flex-col gap-3 p-4 rounded-xl bg-n-slate-2 dark:bg-n-alpha-2"
      data-balao
    >
      <p class="m-0 text-xs font-semibold text-n-slate-11">
        {{
          ligada
            ? $t('HORARIO_DO_CANAL.PARTE.MENSAGENS.COMO_VE')
            : $t('HORARIO_DO_CANAL.PARTE.MENSAGENS.SE_LIGAR')
        }}
      </p>
      <div
        class="flex flex-col gap-2 max-w-sm px-4 py-3 text-sm leading-relaxed bg-n-solid-1 rounded-2xl rounded-tl-md ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
        :class="ligada ? 'text-n-slate-12' : 'text-n-slate-11'"
      >
        <p class="m-0 break-words whitespace-pre-line" data-texto-do-balao>
          {{ noBalao }}
        </p>
        <slot name="balao" />
      </div>

      <form
        v-if="editando"
        class="flex flex-col gap-3"
        data-edicao
        @submit.prevent="salvar"
      >
        <label :for="idDoTexto" class="text-sm font-medium text-n-slate-12">
          {{ $t('HORARIO_DO_CANAL.PARTE.MENSAGENS.TEXTO') }}
        </label>
        <TextArea
          :id="idDoTexto"
          v-model="rascunho"
          :max-length="maximo"
          show-character-count
          auto-height
          min-height="5rem"
          autofocus
        />
        <slot name="edicao" />
        <div class="flex flex-wrap items-center gap-3">
          <NextButton
            type="submit"
            data-salvar-texto
            :label="$t('HORARIO_DO_CANAL.PARTE.MENSAGENS.SALVAR')"
            :is-loading="salvando"
            :disabled="vazio"
            class="min-h-11"
          />
          <NextButton
            type="button"
            slate
            faded
            data-cancelar
            :label="$t('HORARIO_DO_CANAL.PARTE.MENSAGENS.CANCELAR')"
            class="min-h-11"
            @click="fechar"
          />
        </div>
      </form>
      <button
        v-else-if="podeMudar && (ligada || !soEditaLigada)"
        ref="botaoEditar"
        type="button"
        data-editar
        class="inline-flex items-center self-start gap-1.5 px-1 text-sm font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="abrir"
      >
        {{ $t('HORARIO_DO_CANAL.PARTE.MENSAGENS.EDITAR') }}
      </button>
    </div>

    <slot name="depois" />
  </div>
</template>
