<script setup>
// #4012 — a mensagem que a pessoa recebe ao chegar pelo link. O texto só muda quando a pessoa salva; sem salvar, o que ela
// escreveu continua na tela.
import { computed, nextTick, ref, watch } from 'vue';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import LinkComIcone from './LinkComIcone.vue';

const props = defineProps({
  mensagem: { type: String, required: true },
  // Quem continua a conversa; vazio quando é a equipe.
  agente: { type: String, default: '' },
  podeMudar: { type: Boolean, default: false },
  // (mensagem) => se salvou.
  salvar: { type: Function, required: true },
});
// O texto que a pessoa está escrevendo, para a prévia; null fora da edição.
const rascunho = defineModel('rascunho', { type: String, default: null });

// O limite da Instagram::Porta.
const LIMITE = 300;
const campo = ref(null);
const raiz = ref(null);
const salvando = ref(false);
const naoSalvou = ref(false);
const tentouVazia = ref(false);
const editando = computed(() => rascunho.value !== null);
const vazia = computed(() => !rascunho.value?.trim());
const faltaTexto = computed(() => tentouVazia.value && vazia.value);
const pendente = computed(
  () => editando.value && rascunho.value.trim() !== props.mensagem
);

const abrir = async () => {
  naoSalvou.value = false;
  tentouVazia.value = false;
  rascunho.value = props.mensagem;
  await nextTick();
  campo.value?.focus();
};
const fechar = async () => {
  rascunho.value = null;
  await nextTick();
  raiz.value?.querySelector('[data-mudar-mensagem]')?.focus();
};
const gravar = async () => {
  tentouVazia.value = vazia.value;
  if (vazia.value) campo.value?.focus();
  if (vazia.value || salvando.value) return false;
  salvando.value = true;
  const deu = await props.salvar(rascunho.value.trim());
  salvando.value = false;
  naoSalvou.value = !deu;
  if (deu) fechar();
  return deu;
};
// Sem permissão ou com o login caído no meio, a edição não fica aberta sem saída.
watch(
  () => props.podeMudar,
  pode => {
    if (!pode) rascunho.value = null;
  }
);

defineExpose({ pendente, salvarPendente: gravar });
</script>

<template>
  <form
    v-if="editando"
    class="flex flex-col gap-4 pt-5 border-t border-n-weak"
    data-mudando-mensagem
    @submit.prevent="gravar"
  >
    <div class="flex flex-col gap-2">
      <label
        for="mensagem-do-link"
        class="m-0 text-sm font-semibold text-n-slate-12"
      >
        {{ $t('INSTAGRAM_PORTAS.LINK.RECEBE') }}
      </label>
      <textarea
        id="mensagem-do-link"
        ref="campo"
        v-model="rascunho"
        rows="3"
        :maxlength="LIMITE"
        :readonly="salvando"
        :aria-label="$t('INSTAGRAM_PORTAS.LINK.CAMPO')"
        :aria-invalid="faltaTexto || undefined"
        :aria-describedby="
          faltaTexto ? 'mensagem-do-link-falta' : 'mensagem-do-link-conta'
        "
        class="block w-full h-auto min-h-24 px-3.5 py-3 m-0 text-base leading-6 border-0 resize-none rounded-xl bg-n-solid-1 text-n-slate-12 ring-inset [field-sizing:content] focus:outline-none dark:focus:outline-none focus-visible:ring-2"
        :class="
          faltaTexto
            ? 'ring-2 ring-n-ruby-11 focus-visible:!outline focus-visible:!outline-2 focus-visible:!outline-offset-2 focus-visible:!outline-n-blue-11'
            : 'ring-1 ring-n-slate-7 focus-visible:ring-n-blue-11'
        "
        data-campo-da-mensagem
      />
      <div class="flex items-start justify-between gap-3 text-sm">
        <p
          v-if="faltaTexto"
          id="mensagem-do-link-falta"
          class="flex items-start gap-1.5 m-0 leading-5 text-n-ruby-11"
          role="alert"
          data-sem-mensagem
        >
          <span
            class="i-lucide-circle-alert size-4 mt-0.5 shrink-0"
            aria-hidden="true"
          />
          {{ $t('INSTAGRAM_PORTAS.LINK.VAZIA') }}
        </p>
        <span
          id="mensagem-do-link-conta"
          class="ms-auto leading-5 tabular-nums text-n-slate-11 shrink-0"
        >
          {{ `${rascunho.length}/${LIMITE}` }}
        </span>
      </div>
    </div>
    <AvisoDaJornada
      v-if="naoSalvou"
      tom="rubi"
      icone="i-lucide-circle-alert"
      alerta
      data-mensagem-nao-salvou
      :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_SALVOU.TITULO')"
      :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_SALVOU.TEXTO')"
    />
    <div class="flex flex-col gap-3 sm:flex-row sm:flex-wrap">
      <BotaoDaJornada
        tipo="submit"
        :icone="naoSalvou ? 'i-lucide-refresh-cw' : ''"
        :rotulo="
          naoSalvou
            ? $t('INSTAGRAM_PORTAS.PERGUNTAS.TENTAR')
            : $t('INSTAGRAM_PORTAS.LINK.SALVAR')
        "
        :carregando="salvando"
        :disabled="salvando"
        data-salvar-mensagem
      />
      <BotaoDaJornada
        secundario
        :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.CANCELAR')"
        :disabled="salvando"
        data-cancelar-mensagem
        @click="fechar"
      />
    </div>
  </form>
  <div
    v-else
    ref="raiz"
    class="flex flex-col gap-3 pt-3 border-t border-n-weak"
    data-mensagem-do-link
  >
    <div
      class="flex items-center justify-between gap-3"
      :class="podeMudar ? 'min-h-11' : 'pt-2'"
    >
      <p class="m-0 text-sm font-semibold text-n-slate-12">
        {{ $t('INSTAGRAM_PORTAS.LINK.RECEBE') }}
      </p>
      <LinkComIcone
        v-if="podeMudar"
        class="!self-center shrink-0"
        icone="i-lucide-pencil"
        :rotulo="$t('INSTAGRAM_PORTAS.LINK.MUDAR')"
        :aria-label="$t('INSTAGRAM_PORTAS.LINK.MUDAR_NOME')"
        data-mudar-mensagem
        @click="abrir"
      />
    </div>
    <p
      class="self-start m-0 px-4 py-3 text-base leading-relaxed whitespace-pre-line rounded-2xl rounded-es-md bg-n-alpha-2 text-n-slate-12 [overflow-wrap:anywhere]"
      data-mensagem
    >
      {{ mensagem }}
    </p>
    <p class="m-0 text-sm leading-relaxed text-n-slate-11 text-pretty">
      {{
        agente
          ? $t('INSTAGRAM_PORTAS.LINK.QUANDO', { agente })
          : $t('INSTAGRAM_PORTAS.LINK.QUANDO_EQUIPE')
      }}
    </p>
  </div>
</template>
