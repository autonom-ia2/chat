<script setup>
// #3793 PR 5 — "Fazer com a ajuda da IA": a instrução pronta para o Claude, o ChatGPT ou o Gemini do navegador fazerem o
// guia da chave junto com a pessoa. A instrução prende a IA aos sites do Google ou da Microsoft, pede o "pode" antes de
// cada clique que cria ou salva, e manda parar antes do último clique: a chave secreta aparece na tela nessa hora, e só
// a pessoa copia. Ela nunca passa pelo chat da IA. Quem ainda não tem IA no navegador vê como instalar (x1).
import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PassoDoGuia from './PassoDoGuia.vue';
import { useContextoDoEmail } from './contexto';
import {
  PAGINA_DO_CHATGPT,
  PAGINA_DO_CLAUDE,
  linkDaMicrosoft,
  linkDoGoogle,
} from './emailDaJornada';

defineProps({
  passo: { type: String, required: true },
});

const { t } = useI18n();
const ctx = useContextoDoEmail();
const microsoft = computed(() => ctx.provedor.value === 'microsoft');
const pessoal = computed(() => !microsoft.value && ctx.gmailPessoal.value);
const lado = computed(() => (microsoft.value ? 'MICROSOFT' : 'GOOGLE'));
const valores = computed(() => ({
  marca: ctx.marca.value,
  app: ctx.app.value,
  email: ctx.email.value,
  callback: ctx.chave.value.callback,
}));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const ti = chave => t(`CONECTAR_EMAIL.IA.INSTRUCAO.${chave}`, valores.value);

const instrucao = computed(() => {
  const l = lado.value;
  const roteiro = microsoft.value
    ? ['M1', 'M2', 'M3', 'M4', 'M5']
    : [
        ...(pessoal.value ? ['G0_PESSOAL', 'G1_PESSOAL'] : ['G1']),
        'G2',
        pessoal.value ? 'G3_PESSOAL' : 'G3',
        'G4',
        'G5',
      ];
  return [
    ti(`ABERTURA_${l}`),
    '',
    ti('REGRAS'),
    ti(`R1_${l}`),
    ti('R2'),
    ti(`R3_${l}`),
    ti(`R4_${l}`),
    ti(`R5_${l}`),
    '',
    ti('ROTEIRO'),
    ...roteiro.map(ti),
  ].join('\n');
});

const copiado = ref('');
let volta;
let saiu = false;
const copiar = async () => {
  let copiou = true;
  try {
    await copyTextToClipboard(instrucao.value);
  } catch {
    copiou = false;
  }
  if (saiu) return;
  copiado.value = copiou ? 'COPIADO' : 'NAO_COPIOU';
  clearTimeout(volta);
  volta = setTimeout(() => {
    copiado.value = '';
  }, 3000);
};
onBeforeUnmount(() => {
  saiu = true;
  clearTimeout(volta);
});

const linkDoConsole = computed(() =>
  microsoft.value
    ? linkDaMicrosoft('registrar')
    : linkDoGoogle('projeto', ctx.email.value, pessoal.value)
);
const rotulo = computed(() =>
  microsoft.value
    ? t('CONECTAR_EMAIL.GUIA.CHAVE_DA_MICROSOFT')
    : t('CONECTAR_EMAIL.GUIA.CHAVE_DO_GOOGLE')
);

// Instalar (x1): a IA que a pessoa já usa. Nada vem marcado: quem escolhe é ela.
const IAS = ['CLAUDE', 'CHATGPT', 'GEMINI'];
const ia = ref('');

const LINK =
  'inline-flex items-center justify-center gap-2 px-5 text-base font-semibold transition min-h-12 rounded-xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11';
const SUBLINHADO =
  'px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11';
</script>

<template>
  <PassoDoGuia
    v-if="passo !== 'x1'"
    data-com-a-ia
    :rotulo="rotulo"
    :titulo="$t('CONECTAR_EMAIL.IA.CARTAO')"
    :texto="$t('CONECTAR_EMAIL.IA.TEXTO')"
    :email="ctx.email.value"
    motivo-da-ajuda="CHAVE"
  >
    <ol class="flex flex-col gap-5 p-0 m-0 list-none">
      <li class="flex gap-4">
        <span
          class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-8 bg-n-alpha-2 text-n-slate-12"
          aria-hidden="true"
        >
          {{ 1 }}
        </span>
        <div class="flex flex-col flex-1 min-w-0 gap-3 pt-1">
          <p class="m-0 text-base text-n-slate-12">
            {{ $t('CONECTAR_EMAIL.IA.A') }}
          </p>
          <div class="flex flex-col gap-2 sm:flex-row sm:items-center">
            <button
              type="button"
              data-copiar-instrucao
              class="bg-n-brand text-white hover:brightness-110"
              :class="[LINK]"
              @click="copiar"
            >
              <span
                class="size-5"
                :class="
                  copiado === 'COPIADO' ? 'i-lucide-check' : 'i-lucide-copy'
                "
                aria-hidden="true"
              />
              {{
                copiado === 'COPIADO'
                  ? $t('CONECTAR_EMAIL.GUIA.COPIADO')
                  : $t('CONECTAR_EMAIL.IA.COPIAR')
              }}
            </button>
          </div>
          <p
            v-if="copiado === 'NAO_COPIOU'"
            role="status"
            class="m-0 text-sm text-n-ruby-11"
          >
            {{ $t('CONECTAR_EMAIL.GUIA.NAO_COPIOU') }}
          </p>
          <details
            class="rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak group"
          >
            <summary
              class="flex items-center gap-2 px-4 text-base font-semibold list-none cursor-pointer min-h-12 text-n-slate-12 rounded-2xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [&::-webkit-details-marker]:hidden"
            >
              <span
                class="transition i-lucide-chevron-right size-4 group-open:rotate-90 rtl:rotate-180"
                aria-hidden="true"
              />
              {{ $t('CONECTAR_EMAIL.IA.VER') }}
            </summary>
            <pre
              data-instrucao
              class="px-4 pb-4 m-0 font-sans text-sm leading-relaxed break-words whitespace-pre-wrap text-n-slate-12"
              >{{ instrucao }}</pre
            >
          </details>
        </div>
      </li>
      <li class="flex gap-4">
        <span
          class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-8 bg-n-alpha-2 text-n-slate-12"
          aria-hidden="true"
        >
          {{ 2 }}
        </span>
        <div class="flex flex-col flex-1 min-w-0 gap-3 pt-1">
          <p class="m-0 text-base text-n-slate-12">
            {{
              microsoft
                ? $t('CONECTAR_EMAIL.IA.B_MICROSOFT')
                : $t('CONECTAR_EMAIL.IA.B_GOOGLE')
            }}
          </p>
          <a
            :href="linkDoConsole"
            target="_blank"
            rel="noopener noreferrer"
            class="self-start bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2"
            :class="[LINK]"
          >
            {{
              microsoft
                ? $t('CONECTAR_EMAIL.IA.ABRIR_MICROSOFT')
                : $t('CONECTAR_EMAIL.IA.ABRIR_GOOGLE')
            }}
            <span class="i-lucide-external-link size-4" aria-hidden="true" />
          </a>
        </div>
      </li>
      <li class="flex gap-4">
        <span
          class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-8 bg-n-alpha-2 text-n-slate-12"
          aria-hidden="true"
        >
          {{ 3 }}
        </span>
        <div class="flex flex-col flex-1 min-w-0 gap-3 pt-1">
          <p class="m-0 text-base text-n-slate-12">
            {{
              microsoft
                ? $t('CONECTAR_EMAIL.IA.C_MICROSOFT')
                : $t('CONECTAR_EMAIL.IA.C_GOOGLE')
            }}
          </p>
          <div class="flex flex-col sm:flex-row">
            <BotaoDaJornada
              data-colar
              secundario
              seta
              :rotulo="
                microsoft
                  ? $t('CONECTAR_EMAIL.IA.COLAR_CODIGOS')
                  : $t('CONECTAR_EMAIL.IA.COLAR_CHAVE')
              "
              @click="ctx.ir(microsoft ? 'm2' : 'g5')"
            />
          </div>
        </div>
      </li>
    </ol>

    <div
      class="flex flex-col gap-2 p-4 rounded-2xl bg-n-teal-2 ring-1 ring-inset ring-n-teal-6"
      data-combinado
    >
      <p
        class="flex items-center gap-2 m-0 text-base font-semibold text-n-slate-12"
      >
        <span
          class="i-lucide-shield-check size-5 text-n-teal-11"
          aria-hidden="true"
        />
        {{ $t('CONECTAR_EMAIL.IA.COMBINADO') }}
      </p>
      <ul
        class="flex flex-col gap-1.5 p-0 m-0 list-none text-base text-n-slate-12"
      >
        <li class="flex gap-2">
          <span
            class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
            aria-hidden="true"
          /><span>{{ $t('CONECTAR_EMAIL.IA.COMBINADO_1') }}</span>
        </li>
        <li class="flex gap-2">
          <span
            class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
            aria-hidden="true"
          /><span>{{ $t('CONECTAR_EMAIL.IA.COMBINADO_2') }}</span>
        </li>
      </ul>
    </div>

    <div class="flex flex-col gap-1">
      <p
        class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
      >
        {{ $t('CONECTAR_EMAIL.IA.SEM_IA') }}
        <button
          type="button"
          data-instalar
          :class="SUBLINHADO"
          @click="ctx.ir('x1')"
        >
          {{ $t('CONECTAR_EMAIL.IA.INSTALAR') }}
        </button>
      </p>
      <p
        class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
      >
        {{ $t('CONECTAR_EMAIL.IA.SEM_IA_LINK') }}
        <button
          type="button"
          data-seguir-guia
          :class="SUBLINHADO"
          @click="ctx.ir(microsoft ? 'm0' : 'g0')"
        >
          {{ $t('CONECTAR_EMAIL.IA.SEGUIR_GUIA') }}
        </button>
      </p>
    </div>
  </PassoDoGuia>

  <PassoDoGuia
    v-else
    data-instalar-ia
    :rotulo="rotulo"
    :titulo="$t('CONECTAR_EMAIL.IA.INSTALAR_TITULO')"
    :texto="$t('CONECTAR_EMAIL.IA.INSTALAR_TEXTO')"
    :email="ctx.email.value"
    motivo-da-ajuda="CHAVE"
  >
    <fieldset class="flex flex-col gap-3 p-0 m-0 border-0">
      <legend class="mb-3 text-base font-semibold text-n-slate-12">
        {{ $t('CONECTAR_EMAIL.IA.INSTALAR_ESCOLHA') }}
      </legend>
      <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <label
          v-for="qual in IAS"
          :key="qual"
          :data-ia="qual"
          class="flex items-start gap-3 px-4 py-3 cursor-pointer min-h-14 rounded-2xl ring-1 ring-inset has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
          :class="
            ia === qual
              ? 'bg-n-blue-2 ring-n-blue-7'
              : 'bg-n-alpha-1 ring-n-weak hover:bg-n-alpha-2'
          "
        >
          <input
            v-model="ia"
            type="radio"
            name="qual-ia"
            :value="qual"
            class="mt-1 size-4 accent-n-blue-9"
          />
          <span class="flex flex-col">
            <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
            <span class="text-base font-semibold text-n-slate-12">{{
              $t(`CONECTAR_EMAIL.IA.${qual}.NOME`)
            }}</span>
            <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
            <span class="text-sm text-n-slate-11">{{
              $t(`CONECTAR_EMAIL.IA.${qual}.TEXTO`)
            }}</span>
          </span>
        </label>
      </div>
    </fieldset>
    <ol
      v-if="ia"
      class="flex flex-col gap-4 p-0 m-0 list-none"
      data-passos-da-ia
    >
      <li v-for="n in [1, 2, 3]" :key="n" class="flex gap-4">
        <span
          class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-8 bg-n-alpha-2 text-n-slate-12"
          aria-hidden="true"
          >{{ n }}</span
        >
        <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
        <p class="pt-1 m-0 text-base text-n-slate-12">
          {{ $t(`CONECTAR_EMAIL.IA.${ia}.P${n}`) }}
        </p>
      </li>
    </ol>
    <a
      v-if="ia === 'CLAUDE' || ia === 'CHATGPT'"
      :href="ia === 'CLAUDE' ? PAGINA_DO_CLAUDE : PAGINA_DO_CHATGPT"
      target="_blank"
      rel="noopener noreferrer"
      data-abrir-claude
      class="self-start text-white bg-n-brand hover:brightness-110"
      :class="[LINK]"
    >
      {{
        ia === 'CLAUDE'
          ? $t('CONECTAR_EMAIL.IA.CLAUDE.ABRIR')
          : $t('CONECTAR_EMAIL.IA.CHATGPT.ABRIR')
      }}
      <span class="i-lucide-external-link size-4" aria-hidden="true" />
    </a>
    <div class="flex flex-col sm:flex-row">
      <BotaoDaJornada
        data-voltar-instrucao
        :secundario="ia !== 'GEMINI'"
        icone="i-lucide-arrow-left"
        :rotulo="$t('CONECTAR_EMAIL.IA.VOLTAR')"
        @click="ctx.ir('x0')"
      />
    </div>
  </PassoDoGuia>
</template>
