<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import MensagemFinal from './MensagemFinal.vue';
import {
  BOTAO_LIMIT,
  FRASE_LIMIT,
  longoParaBotao,
  temLinkNoTexto,
} from './caminhoDoPrivado';

// O caminho de "Só quem me segue", para o dono testar antes de ligar: o Direct como a pessoa vê. Ele toca nos botões no
// lugar dela, e a lista ao lado acende a parte em que ela está. O primeiro "Já sigo" mostra o que acontece com quem tocou
// sem seguir. Nada é enviado. "Mudar" abre o texto daquela parte; a conversa acompanha na hora.
const props = defineProps({
  // Um comentário do post que é o caso, ou null (exemplo).
  comment: { type: Object, default: null },
  // O que a IA escreveria no comentário; sem isso, vale a frase do dono (`phrase`), que ele pode mudar aqui.
  writtenComment: { type: String, default: '' },
  // A IA está escrevendo a resposta do comentário de novo.
  escrevendo: { type: Boolean, default: false },
  noAnuncio: { type: Boolean, default: false },
  // No anúncio nas duas redes, o caminho é só do Instagram.
  comFacebook: { type: Boolean, default: false },
  message: { type: String, required: true },
  // { title, url } ou null.
  button: { type: Object, default: null },
  // { name, type, size, url } ou null.
  file: { type: Object, default: null },
});
const textos = defineModel({ type: Object, required: true });
const soTexto = computed(
  () => !props.button && !props.file && !temLinkNoTexto(props.message)
);
const phrase = defineModel('phrase', { type: String, required: true });

const { t } = useI18n();
const KEY = 'META_ADS_COMMENTS_AI.CAMINHO';
// 0 comentou e recebeu o botão; 1 tocou; 2 disse que segue sem seguir; 3 seguiu e recebeu.
const momento = ref(0);
const ULTIMO = 3;
const conversa = ref(null);
const celular = ref(null);
const descer = () => {
  if (conversa.value) conversa.value.scrollTop = conversa.value.scrollHeight;
};
const andar = async () => {
  momento.value += 1;
  await nextTick();
  descer();
  // Sem preventScroll: no celular, o próximo botão pode ter ficado atrás da barra do pé.
  conversa.value?.querySelector('[data-ia-caminho-tocar]')?.focus();
};
const deNovo = () => {
  momento.value = 0;
  if (conversa.value) conversa.value.scrollTop = 0;
};

const PARTES = [
  { key: 'BUTTON', campos: ['opening', 'opening_button'] },
  { key: 'FOLLOW', campos: ['ask', 'ask_button', 'not_yet'] },
  { key: 'GETS', campos: [] },
];
const parteAgora = computed(() => [0, 1, 1, 2][momento.value]);
const editando = ref(null);
// Abrir um texto leva a conversa até ele, para o dono ver a mudança enquanto escreve.
const MOMENTO_DA_PARTE = { BUTTON: 0, FOLLOW: 2 };
const editar = async key => {
  editando.value = editando.value === key ? null : key;
  if (!editando.value) return;
  momento.value = MOMENTO_DA_PARTE[key];
  await nextTick();
  if (conversa.value)
    conversa.value.scrollTop =
      key === 'BUTTON' ? 0 : conversa.value.scrollHeight;
};
const pronto = async () => {
  editando.value = null;
  await nextTick();
  celular.value?.scrollIntoView({ block: 'nearest' });
};
// O botão da vez, pelo nome que está nele.
const botaoDaVez = computed(() =>
  momento.value === 0 ? textos.value.opening_button : textos.value.ask_button
);
const mudar = (campo, valor) => {
  textos.value = { ...textos.value, [campo]: valor };
};
// Campo vazio ao sair volta ao texto pronto: a pessoa nunca recebe uma mensagem em branco.
const conferir = campo => {
  if (!textos.value[campo].trim())
    mudar(campo, t(`${KEY}.DEFAULTS.${campo.toUpperCase()}`));
};
const ehBotao = campo => campo.endsWith('_button');
const ondeComentou = computed(() => {
  if (!props.comment) return 'ON_SAMPLE';
  return props.noAnuncio ? 'ON_AD' : 'ON_POST';
});
const quem = computed(() => (props.comment ? `@${props.comment.author}` : ''));

const BOLHA =
  'm-0 flex w-fit max-w-[88%] flex-col gap-2 rounded-2xl rounded-bl-md bg-n-alpha-2 p-2 text-sm leading-5 text-n-slate-12';
const DELA =
  'm-0 w-fit max-w-[80%] self-end rounded-2xl rounded-br-md bg-n-violet-9 px-3.5 py-2 text-sm leading-5 text-white';
const BOTAO =
  'flex min-h-11 w-full min-w-[12rem] items-center justify-center rounded-xl border-0 px-3 text-center text-sm font-semibold';
const VIVO =
  'cursor-pointer scroll-mb-40 bg-n-blue-9 text-white shadow-sm hover:opacity-90 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand focus-visible:ring-offset-2 sm:scroll-mb-28';
const TOCADO = 'bg-n-solid-1 text-n-slate-11';
const FIELD =
  '!mb-0 w-full resize-none rounded-xl !bg-n-solid-1 px-3 py-2 text-base font-normal leading-6 text-n-slate-12 ring-1 ring-inset ring-n-weak focus:outline-none focus:ring-2 focus:ring-n-brand';
</script>

<template>
  <div
    data-ia-caminho
    :data-momento="momento"
    class="grid gap-6 sm:grid-cols-[minmax(0,1fr)_20rem]"
  >
    <div class="order-last flex flex-col gap-3 sm:order-first">
      <ol class="m-0 flex list-none flex-col p-0">
        <li
          v-for="(parte, indice) in PARTES"
          :key="parte.key"
          :data-ia-caminho-parte="parte.key"
          :aria-current="indice === parteAgora ? 'step' : undefined"
          class="flex gap-3"
        >
          <span class="flex flex-col items-center" aria-hidden="true">
            <span
              class="flex size-8 shrink-0 items-center justify-center rounded-full text-sm font-semibold transition-colors"
              :class="
                indice <= parteAgora
                  ? 'bg-n-blue-9 text-white'
                  : 'bg-n-alpha-2 text-n-slate-11'
              "
            >
              <span
                v-if="indice < parteAgora || momento === ULTIMO"
                class="i-lucide-check size-4"
              />
              <template v-else>{{ indice + 1 }}</template>
            </span>
            <span
              v-if="indice < PARTES.length - 1"
              class="w-0.5 flex-1"
              :class="indice < parteAgora ? 'bg-n-blue-9' : 'bg-n-alpha-2'"
            />
          </span>
          <div class="flex min-w-0 flex-1 flex-col pb-5">
            <p class="m-0 pt-1 text-base font-semibold text-n-slate-12">
              {{ $t(`${KEY}.PARTS.${parte.key}.TITLE`) }}
            </p>
            <p class="m-0 text-sm leading-6 text-n-slate-11">
              {{ $t(`${KEY}.PARTS.${parte.key}.TEXT`) }}
            </p>
            <button
              v-if="parte.campos.length && editando !== parte.key"
              type="button"
              :data-ia-caminho-mudar="parte.key"
              class="-ms-2 min-h-11 w-fit rounded-lg border-0 bg-transparent px-2 text-sm font-medium text-n-blue-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
              @click="editar(parte.key)"
            >
              {{ $t(`${KEY}.CHANGE`) }}
            </button>
            <div
              v-if="editando === parte.key"
              class="mt-3 flex flex-col gap-4 rounded-xl bg-n-alpha-1 p-3"
            >
              <label
                v-if="parte.key === 'BUTTON' && !writtenComment"
                class="flex flex-col gap-1.5 text-sm font-medium text-n-slate-12"
              >
                {{ $t(`${KEY}.FIELDS.PHRASE`) }}
                <input
                  v-model="phrase"
                  type="text"
                  data-ia-caminho-frase
                  :maxlength="FRASE_LIMIT"
                  :class="FIELD"
                  class="min-h-11"
                />
              </label>
              <label
                v-for="campo in parte.campos"
                :key="campo"
                class="flex flex-col gap-1.5 text-sm font-medium text-n-slate-12"
              >
                {{ $t(`${KEY}.FIELDS.${campo.toUpperCase()}`) }}
                <input
                  v-if="ehBotao(campo)"
                  type="text"
                  :value="textos[campo]"
                  :maxlength="BOTAO_LIMIT"
                  :class="FIELD"
                  class="min-h-11"
                  @input="mudar(campo, $event.target.value)"
                  @blur="conferir(campo)"
                />
                <textarea
                  v-else
                  :value="textos[campo]"
                  :class="FIELD"
                  class="h-auto min-h-[4.5rem] [field-sizing:content]"
                  :aria-invalid="longoParaBotao(textos[campo])"
                  @input="mudar(campo, $event.target.value)"
                  @blur="conferir(campo)"
                />
                <span
                  v-if="!ehBotao(campo) && longoParaBotao(textos[campo])"
                  role="alert"
                  class="font-medium text-n-ruby-11"
                >
                  {{ $t('META_ADS_COMMENTS_AI.DONO.WHAT.TOO_LONG') }}
                </span>
              </label>
              <Button
                data-ia-caminho-pronto
                variant="faded"
                color="slate"
                icon="i-lucide-check"
                :label="$t(`${KEY}.DONE`)"
                class="!min-h-11 w-fit !rounded-xl"
                @click="pronto"
              />
            </div>
          </div>
        </li>
      </ol>
    </div>

    <div ref="celular" class="flex flex-col gap-3">
      <p
        data-ia-caminho-dica
        role="status"
        class="m-0 flex items-start gap-2 rounded-xl bg-n-blue-2 px-3 py-2.5 text-sm font-medium leading-6 text-n-blue-11"
      >
        <span
          class="mt-1 size-4 shrink-0"
          :class="momento < ULTIMO ? 'i-lucide-pointer' : 'i-lucide-check'"
          aria-hidden="true"
        />
        {{
          momento < ULTIMO
            ? $t(`${KEY}.TAP`, { botao: botaoDaVez })
            : $t(`${KEY}.${soTexto ? 'END_ONLY_TEXT' : 'END'}`)
        }}
      </p>
      <div
        class="flex h-[30rem] flex-col overflow-hidden rounded-[2rem] bg-n-solid-1 shadow-lg ring-1 ring-n-strong"
      >
        <div
          class="flex items-center gap-2 border-0 border-b border-solid border-n-weak px-4 py-3"
        >
          <span class="i-woot-instagram-color size-5" aria-hidden="true" />
          <p class="m-0 text-sm font-semibold text-n-slate-12">
            {{ $t(`${KEY}.PHONE`) }}
          </p>
        </div>
        <div
          ref="conversa"
          data-ia-caminho-conversa
          role="log"
          :aria-label="$t(`${KEY}.PHONE`)"
          class="flex flex-1 flex-col gap-3 overflow-y-auto p-4"
        >
          <div class="flex flex-col gap-1 rounded-xl bg-n-alpha-1 p-3">
            <p class="m-0 text-xs font-medium text-n-slate-11">
              {{ $t(`${KEY}.${ondeComentou}`) }}
            </p>
            <p class="m-0 text-sm leading-5 text-n-slate-12">
              <span v-if="quem" class="font-semibold">{{ quem }}</span>
              {{ comment ? comment.text : $t(`${KEY}.SAMPLE`) }}
            </p>
            <p
              data-ia-caminho-resposta
              class="m-0 text-sm leading-5 text-n-slate-11"
              :class="{ 'animate-pulse': escrevendo }"
            >
              <span
                class="i-lucide-corner-down-right size-3.5 align-middle"
                aria-hidden="true"
              />
              {{ writtenComment || phrase }}
            </p>
          </div>

          <div :class="BOLHA">
            <span class="whitespace-pre-line px-1.5 pt-1">
              {{ textos.opening }}
            </span>
            <button
              type="button"
              :data-ia-caminho-tocar="momento === 0 ? '' : undefined"
              :disabled="momento > 0"
              :class="[BOTAO, momento === 0 ? VIVO : TOCADO]"
              @click="andar"
            >
              {{ textos.opening_button }}
            </button>
          </div>

          <template v-if="momento >= 1">
            <p :class="DELA">{{ textos.opening_button }}</p>
            <div :class="BOLHA">
              <span class="whitespace-pre-line px-1.5 pt-1">
                {{ textos.ask }}
              </span>
              <button
                type="button"
                :data-ia-caminho-tocar="momento === 1 ? '' : undefined"
                :disabled="momento > 1"
                :class="[BOTAO, momento === 1 ? VIVO : TOCADO]"
                @click="andar"
              >
                {{ textos.ask_button }}
              </button>
            </div>
          </template>

          <template v-if="momento >= 2">
            <p :class="DELA">{{ textos.ask_button }}</p>
            <p
              class="m-0 flex items-center justify-center gap-1.5 text-center text-xs font-medium text-n-amber-11"
            >
              <span class="i-lucide-eye size-4 shrink-0" aria-hidden="true" />
              {{ $t(`${KEY}.CHECK_NO`) }}
            </p>
            <div :class="BOLHA">
              <span class="whitespace-pre-line px-1.5 pt-1">
                {{ textos.not_yet }}
              </span>
              <button
                type="button"
                :data-ia-caminho-tocar="momento === 2 ? '' : undefined"
                :disabled="momento > 2"
                :class="[BOTAO, momento === 2 ? VIVO : TOCADO]"
                @click="andar"
              >
                {{ textos.ask_button }}
              </button>
            </div>
          </template>

          <template v-if="momento >= ULTIMO">
            <p :class="DELA">{{ textos.ask_button }}</p>
            <p
              class="m-0 flex items-center justify-center gap-1.5 text-center text-xs font-medium text-n-teal-11"
            >
              <span class="i-lucide-check size-4 shrink-0" aria-hidden="true" />
              {{ $t(`${KEY}.CHECK_YES`) }}
            </p>
            <MensagemFinal
              data-ia-caminho-final
              :message="message"
              :button="button"
              :file="file"
              @carregou="descer"
            />
          </template>
        </div>
      </div>
      <Button
        v-if="momento === ULTIMO"
        data-ia-caminho-de-novo
        variant="faded"
        color="slate"
        icon="i-lucide-rotate-ccw"
        :label="$t(`${KEY}.AGAIN`)"
        class="!min-h-11 w-full !rounded-xl"
        @click="deNovo"
      />
      <p
        v-if="comFacebook"
        data-ia-caminho-facebook
        class="m-0 text-center text-sm leading-6 text-n-slate-11"
      >
        {{ $t(`${KEY}.FACEBOOK`) }}
      </p>
    </div>
  </div>
</template>
