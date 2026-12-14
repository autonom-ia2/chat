<script setup>
// #3669 (esboço 03, régua nova) — uma mensagem que o canal manda sozinho: o nome, quando ela vai e a chave (salva na
// hora). Desligada, é só essa linha; ligada, vem o balão como o cliente vê (no computador, ao lado do nome). "Editar a mensagem" abre o texto ali mesmo, com o balão mudando junto; o texto salva no botão.
// Slots: `balao` (o que vem no balão depois do texto: carinhas, link, botão), `edicao` (campos a mais ao editar),
// `aviso` (o que vem logo abaixo da linha: chave travada e por quê, erro ao salvar), `depois` (o que vem depois do
// balão, como o aviso da Meta).
import { computed, nextTick, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import ChaveLigaDesliga from './ChaveLigaDesliga.vue';

const props = defineProps({
  titulo: { type: String, required: true },
  icone: { type: String, required: true },
  descricao: { type: String, required: true },
  ligada: { type: Boolean, required: true },
  // O texto gravado; vazio mostra o padrão, que é o que vai quando a chave liga sem texto.
  texto: { type: String, default: '' },
  padrao: { type: String, required: true },
  podeMudar: { type: Boolean, default: true },
  // A chave não pode ligar agora (o porquê e o caminho vêm no slot `aviso`).
  chaveTravada: { type: Boolean, default: false },
  // Travada por regra e desligada: no lugar da chave (que pareceria só desligada), este rótulo curto.
  rotuloTravada: { type: String, default: '' },
  // Sem "Editar a mensagem" no balão (a ação já vem no aviso, como "Trocar a pergunta").
  semEditar: { type: Boolean, default: false },
  rotuloSalvar: { type: String, default: '' },
  salvandoChave: { type: Boolean, default: false },
  maximo: { type: Number, default: 1000 },
  // Salva o texto; devolve true quando deu certo (o editor fecha) e false quando não deu (o texto fica na tela).
  salvarTexto: { type: Function, required: true },
});

const emit = defineEmits(['alternar', 'editando']);
const { t } = useI18n();

const idDaDescricao = useId();
const idDoTexto = useId();
const editando = ref(false);
const rascunho = ref('');
const salvando = ref(false);
const botaoEditar = ref(null);
const raiz = ref(null);

// Ao fechar a edição (salvou ou cancelou), o foco volta para "Editar a mensagem"; sem ele (a edição que abriu pela
// chave, com a mensagem desligada), para a chave.
const fechar = async () => {
  editando.value = false;
  await nextTick();
  (botaoEditar.value || raiz.value?.querySelector('[data-chave]'))?.focus();
};

watch(editando, valor => emit('editando', valor));

// "Como o cliente vê": o nome do contato entra como o cliente o lê, com um nome de exemplo no lugar da variável.
const comoOClienteLe = texto => {
  const nome = t('HORARIO_DO_CANAL.PARTE.MENSAGENS.NOME_DE_EXEMPLO');
  return texto
    .replaceAll('{{contact.name}}', nome)
    .replaceAll('{{contact.first_name}}', nome);
};
const noBalao = computed(() => {
  const atual = editando.value ? rascunho.value : props.texto;
  return comoOClienteLe(atual.trim() ? atual : props.padrao);
});
const vazio = computed(() => !rascunho.value.trim());

const abrir = () => {
  rascunho.value = props.texto || props.padrao;
  editando.value = true;
};
defineExpose({ abrir });

// Um envio de cada vez: o segundo toque não manda de novo (no WhatsApp oficial, seria outro modelo à Meta).
const salvar = async () => {
  if (vazio.value || salvando.value) return;
  salvando.value = true;
  const deu = await props.salvarTexto(rascunho.value.trim());
  salvando.value = false;
  if (deu) fechar();
};
</script>

<template>
  <!-- No computador, uma linha de três colunas: o nome e quando vai, o balão (só ligada) e a chave, que fica sempre na
  mesma beirada. No celular, empilha: nome e chave, aviso, balão. -->
  <div
    ref="raiz"
    class="grid grid-cols-[minmax(0,1fr)_auto] gap-x-4 gap-y-3 md:grid-cols-[minmax(0,1fr)_minmax(0,22rem)_auto] md:gap-x-8"
  >
    <!-- Desligada, sem balão: o nome ocupa também a coluna dele, sem quebrar a descrição à toa. -->
    <div
      class="flex items-start min-w-0 gap-4"
      :class="ligada || editando ? '' : 'md:col-span-2'"
    >
      <span
        class="items-center justify-center hidden size-10 rounded-xl shrink-0 md:flex"
        :class="
          ligada ? 'bg-n-blue-3 text-n-blue-11' : 'bg-n-slate-3 text-n-slate-11'
        "
        aria-hidden="true"
      >
        <span :class="icone" class="size-5" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-0.5">
        <h4 class="m-0 text-base font-semibold text-n-slate-12">
          {{ titulo }}
        </h4>
        <p :id="idDaDescricao" class="m-0 text-sm text-n-slate-11">
          {{ descricao }}
        </p>
      </div>
    </div>

    <div
      class="self-start col-start-2 row-start-1 flex justify-end md:col-start-3"
    >
      <span
        v-if="rotuloTravada && chaveTravada && !ligada"
        class="hidden px-2.5 py-1 text-xs font-semibold rounded-lg md:inline-flex bg-n-slate-3 text-n-slate-11"
        data-chave-travada
      >
        {{ rotuloTravada }}
      </span>
      <!-- #3850: travada e desligada, a chave não faria nada; a frase do aviso diz por quê e dá o caminho. -->
      <ChaveLigaDesliga
        v-else-if="!(chaveTravada && !ligada)"
        :ligada="ligada"
        :rotulo="titulo"
        :descrita-por="idDaDescricao"
        :travada="!podeMudar || chaveTravada || salvandoChave"
        :so-ver="!podeMudar"
        :ocupada="salvandoChave"
        @alternar="emit('alternar', $event)"
      />
    </div>

    <div
      class="flex flex-col col-span-2 gap-3 md:ml-14 empty:hidden md:col-start-1"
    >
      <!-- No celular, o porquê da chave travada abre o aviso (no computador, ele fica no lugar da chave). -->
      <span
        v-if="rotuloTravada && chaveTravada && !ligada"
        class="text-sm font-medium md:hidden text-n-slate-11"
      >
        {{ rotuloTravada }}
      </span>
      <slot name="aviso" />
    </div>

    <div
      v-if="ligada || editando"
      class="flex flex-col min-w-0 col-span-2 gap-1.5 md:col-span-1 md:col-start-2 md:row-start-1"
      data-balao
    >
      <div class="flex items-center justify-between gap-3 min-h-11">
        <p class="m-0 text-xs font-semibold text-n-slate-11">
          {{ $t('HORARIO_DO_CANAL.PARTE.MENSAGENS.COMO_VE') }}
        </p>
        <button
          v-if="podeMudar && ligada && !editando && !semEditar"
          ref="botaoEditar"
          type="button"
          data-editar
          class="inline-flex items-center gap-1.5 -mx-1 px-1 text-sm font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="abrir"
        >
          {{ $t('HORARIO_DO_CANAL.PARTE.MENSAGENS.EDITAR') }}
        </button>
      </div>
      <div
        class="flex flex-col gap-2 px-4 py-3 text-sm leading-relaxed rounded-2xl rounded-tl-md bg-n-slate-2 dark:bg-n-alpha-2 text-n-slate-12"
      >
        <p class="m-0 break-words whitespace-pre-line" data-texto-do-balao>
          {{ noBalao }}
        </p>
        <slot name="balao" />
      </div>
    </div>

    <form
      v-if="editando"
      class="flex flex-col col-span-2 gap-3 md:col-span-2 md:col-start-1 md:ml-14"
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
          :label="rotuloSalvar || $t('HORARIO_DO_CANAL.PARTE.MENSAGENS.SALVAR')"
          :is-loading="salvando"
          :disabled="vazio || salvando"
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

    <div
      class="flex flex-col col-span-2 gap-3 md:ml-14 empty:hidden md:col-start-1"
    >
      <slot name="depois" />
    </div>
  </div>
</template>
