<script setup>
import { computed, nextTick, onBeforeUnmount, ref } from 'vue';
import { uploadFile } from 'dashboard/helper/uploadHelper';
import MensagemFinal from './MensagemFinal.vue';
import {
  ARQUIVO_LIMIT_MB,
  BOTAO_LIMIT,
  arquivoGrande,
  comoOArquivoChega,
  enderecoDoLink,
} from './caminhoDoPrivado';

// O que vai junto da mensagem: um arquivo de qualquer tipo, um link num botão, ou os dois. Sem nenhum, vai só o texto.
// A prévia mostra como a pessoa vê. O arquivo sobe assim que é escolhido (`enviando`); o cuidado guarda o `blobId` dele.
const props = defineProps({
  message: { type: String, default: '' },
  // Com o convite para seguir, a prévia mostra o botão do perfil.
  perfil: { type: Boolean, default: false },
  // Sem o passo de seguir, o arquivo vai sempre num botão (MensagemFinal).
  direto: { type: Boolean, default: false },
  // #4039: quem veio do pedido do material: o que falta é ele, não algo a mais.
  prometido: { type: Boolean, default: false },
  noAnuncio: { type: Boolean, default: false },
});
const aberto = defineModel('aberto', { type: Boolean, required: true });
const link = defineModel('link', { type: String, required: true });
const titulo = defineModel('titulo', { type: String, required: true });
// { name, type, size, url, blobId } ou null. O que já estava guardado vem sem `blobId`.
const arquivo = defineModel('arquivo', { type: Object, default: null });
const enviando = defineModel('enviando', { type: Boolean, default: false });

const KEY = 'META_ADS_COMMENTS_AI';
const nada = computed(() => {
  if (!props.prometido) return 'NONE';
  return props.noAnuncio ? 'PROMISED_AD' : 'PROMISED_POST';
});
const campoLink = ref(null);
const campoArquivo = ref(null);
const saiuDoLink = ref(false);
const cobrado = ref(false);
// O arquivo que não entrou: 'TOO_BIG' ou 'FAILED'.
const recusado = ref('');
// Vazio só vira erro quando ela tenta continuar; errado, assim que ela sai do campo.
const erro = computed(() => {
  if (enderecoDoLink(link.value)) return '';
  if (!link.value.trim()) return cobrado.value ? 'LINK_MISSING' : '';
  return saiuDoLink.value || cobrado.value ? 'LINK_WRONG' : '';
});
const mostrarErro = () => {
  cobrado.value = true;
  campoLink.value?.focus();
};
defineExpose({ mostrarErro });

const criar = async () => {
  aberto.value = true;
  await nextTick();
  campoLink.value?.focus();
};
const tirarLink = () => {
  aberto.value = false;
  link.value = '';
  saiuDoLink.value = false;
  cobrado.value = false;
};
// Sair do passo no meio do envio desiste dele.
let envio = null;
const desistir = () => {
  envio?.abort();
  envio = null;
  enviando.value = false;
};
onBeforeUnmount(desistir);
const escolher = async evento => {
  const [novo] = evento.target.files;
  evento.target.value = '';
  if (!novo) return;
  recusado.value = arquivoGrande(novo) ? 'TOO_BIG' : '';
  if (recusado.value) return;
  const este = new AbortController();
  envio = este;
  enviando.value = true;
  try {
    const { fileUrl, blobId } = await uploadFile(
      novo,
      undefined,
      undefined,
      este.signal
    );
    if (envio !== este) return;
    arquivo.value = {
      name: novo.name,
      type: novo.type,
      size: novo.size,
      url: fileUrl,
      blobId,
    };
  } catch {
    if (envio !== este) return;
    recusado.value = 'FAILED';
  }
  desistir();
};
const chega = computed(() =>
  arquivo.value ? comoOArquivoChega(arquivo.value, props.direto) : null
);
const FIELD =
  '!mb-0 min-h-12 w-full scroll-mb-40 rounded-xl sm:scroll-mb-28 !bg-n-solid-1 px-3 py-2 text-base font-normal leading-6 text-n-slate-12 ring-1 ring-inset focus:outline-none focus:ring-2 focus:ring-n-brand';
const JUNTAR =
  'flex min-h-16 w-full items-center gap-3 rounded-xl border border-dashed border-n-slate-7 bg-transparent px-4 py-3 text-start hover:bg-n-alpha-1 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand';
const TIRAR =
  'min-h-11 shrink-0 rounded-lg border-0 bg-transparent px-2 text-sm font-medium text-n-slate-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand';
</script>

<template>
  <section data-ia-junto class="flex flex-col gap-3">
    <h4 class="m-0 text-base font-semibold text-n-slate-12">
      {{ $t(`${KEY}.ARQUIVO.${prometido ? 'PROMISED_TITLE' : 'TITLE'}`) }}
    </h4>
    <p
      v-if="!arquivo && !aberto"
      data-ia-junto-nada
      class="m-0 -mt-2 text-sm leading-6 text-n-slate-11"
    >
      {{ $t(`${KEY}.ARQUIVO.${nada}`) }}
    </p>
    <div class="grid grid-cols-1 items-start gap-3 sm:grid-cols-2">
      <div
        v-if="enviando"
        data-ia-arquivo-enviando
        role="status"
        class="flex min-h-16 items-center gap-3 rounded-xl bg-n-alpha-1 px-4 py-2"
      >
        <span
          class="i-lucide-loader-circle size-5 shrink-0 animate-spin text-n-blue-11"
          aria-hidden="true"
        />
        <span class="min-w-0 flex-1 text-base font-medium text-n-slate-12">
          {{ $t(`${KEY}.ARQUIVO.SENDING`) }}
        </span>
        <button
          type="button"
          data-ia-arquivo-desistir
          :aria-label="$t(`${KEY}.ARQUIVO.REMOVE_LABEL`)"
          :class="TIRAR"
          @click="desistir"
        >
          {{ $t(`${KEY}.ARQUIVO.REMOVE`) }}
        </button>
      </div>
      <button
        v-else-if="!arquivo"
        type="button"
        data-ia-arquivo-enviar
        :class="JUNTAR"
        @click="campoArquivo?.click()"
      >
        <span
          class="i-lucide-paperclip size-5 shrink-0 text-n-blue-11"
          aria-hidden="true"
        />
        <span class="flex flex-col">
          <span class="text-base font-medium text-n-blue-11">
            {{ $t(`${KEY}.ARQUIVO.ADD`) }}
          </span>
          <span class="text-sm leading-5 text-n-slate-11">
            {{ $t(`${KEY}.ARQUIVO.ADD_HINT`) }}
          </span>
        </span>
      </button>
      <div
        v-else
        data-ia-arquivo-pronto
        class="flex min-h-16 items-center gap-3 rounded-xl bg-n-alpha-1 px-4 py-2"
      >
        <span
          class="i-lucide-circle-check size-5 shrink-0 text-n-teal-11"
          aria-hidden="true"
        />
        <span class="flex min-w-0 flex-1 flex-col">
          <span class="truncate text-base font-medium text-n-slate-12">
            {{ arquivo.name }}
          </span>
          <span data-ia-arquivo-chega class="text-sm leading-5 text-n-slate-11">
            {{
              $t(
                `${KEY}.ARQUIVO.${chega === 'button' ? 'ARRIVES_BUTTON' : 'ARRIVES_CHAT'}`
              )
            }}
          </span>
        </span>
        <button
          type="button"
          data-ia-arquivo-tirar
          :aria-label="$t(`${KEY}.ARQUIVO.REMOVE_LABEL`)"
          :class="TIRAR"
          @click="arquivo = null"
        >
          {{ $t(`${KEY}.ARQUIVO.REMOVE`) }}
        </button>
      </div>
      <button
        v-if="!aberto"
        type="button"
        data-ia-botao-criar
        :class="JUNTAR"
        @click="criar"
      >
        <span
          class="i-lucide-link size-5 shrink-0 text-n-blue-11"
          aria-hidden="true"
        />
        <span class="flex flex-col">
          <span class="text-base font-medium text-n-blue-11">
            {{ $t(`${KEY}.BOTAO.CREATE`) }}
          </span>
          <span class="text-sm leading-5 text-n-slate-11">
            {{ $t(`${KEY}.BOTAO.CREATE_HINT`) }}
          </span>
        </span>
      </button>
      <div
        v-else
        data-ia-botao
        class="flex flex-col gap-4 rounded-xl bg-n-alpha-1 p-4"
      >
        <div class="flex flex-col gap-1.5">
          <div class="flex items-center justify-between gap-3">
            <label
              for="ia-botao-link"
              class="text-sm font-medium text-n-slate-12"
            >
              {{ $t(`${KEY}.BOTAO.LINK`) }}
            </label>
            <button
              type="button"
              data-ia-botao-tirar
              :aria-label="$t(`${KEY}.BOTAO.REMOVE_LABEL`)"
              class="-my-3"
              :class="TIRAR"
              @click="tirarLink"
            >
              {{ $t(`${KEY}.BOTAO.REMOVE`) }}
            </button>
          </div>
          <input
            id="ia-botao-link"
            ref="campoLink"
            v-model="link"
            data-ia-botao-link
            type="text"
            inputmode="url"
            autocomplete="off"
            :aria-invalid="Boolean(erro)"
            :aria-describedby="erro ? 'ia-botao-link-erro' : undefined"
            :placeholder="$t(`${KEY}.BOTAO.LINK_PLACEHOLDER`)"
            :class="[FIELD, erro ? 'ring-n-ruby-8' : 'ring-n-weak']"
            @blur="saiuDoLink = true"
          />
          <p
            v-if="erro"
            id="ia-botao-link-erro"
            role="alert"
            data-ia-botao-link-erro
            class="m-0 text-sm font-medium leading-6 text-n-ruby-11"
          >
            {{ $t(`${KEY}.BOTAO.${erro}`) }}
          </p>
        </div>
        <label
          for="ia-botao-titulo"
          class="flex flex-col gap-1.5 text-sm font-medium text-n-slate-12"
        >
          {{ $t(`${KEY}.BOTAO.LABEL`) }}
          <input
            id="ia-botao-titulo"
            v-model="titulo"
            data-ia-botao-titulo
            type="text"
            :maxlength="BOTAO_LIMIT"
            :class="FIELD"
            class="ring-n-weak"
          />
        </label>
      </div>
    </div>
    <input
      ref="campoArquivo"
      data-ia-arquivo-campo
      type="file"
      class="hidden"
      tabindex="-1"
      aria-hidden="true"
      @change="escolher"
    />
    <p
      v-if="recusado"
      role="alert"
      data-ia-arquivo-recusado
      class="m-0 text-sm font-medium leading-6 text-n-ruby-11"
    >
      {{ $t(`${KEY}.ARQUIVO.${recusado}`, { max: ARQUIVO_LIMIT_MB }) }}
    </p>
    <div
      v-if="arquivo || aberto || perfil"
      data-ia-junto-previa
      class="flex flex-col gap-2 rounded-2xl p-4 ring-1 ring-inset ring-n-weak"
    >
      <p class="m-0 text-sm font-medium text-n-slate-11">
        {{ $t(`${KEY}.BOTAO.PREVIEW`) }}
      </p>
      <MensagemFinal
        :message="message || $t(`${KEY}.BOTAO.PREVIEW_EMPTY`)"
        :file="arquivo"
        :button="
          aberto ? { title: titulo.trim() || $t(`${KEY}.BOTAO.DEFAULT`) } : null
        "
        :direto="direto"
        :perfil="perfil"
      />
    </div>
  </section>
</template>
