<script setup>
import { nextTick, ref, watch } from 'vue';
import { I18nT, useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import AcaoDaCena from '../conectar/AcaoDaCena.vue';
import FiguraDoSite from '../conectar/FiguraDoSite.vue';
import LinkDaCena from '../conectar/LinkDaCena.vue';
import TituloDaCena from '../TituloDaCena.vue';
import { PASSOS } from './usePassoDaChave';

// Um passo no site da OpenAI. O texto diz o que fazer, e não só o nome do botão:
// se o site trocar o nome, ela ainda sabe o que procurar.
const props = defineProps({
  passo: { type: String, required: true },
  numero: { type: Number, required: true },
  abriu: { type: Boolean, default: false },
  conferindo: { type: Boolean, default: false },
  errada: { type: Boolean, default: false },
});
const emit = defineEmits(['abrir', 'seguir', 'conferir', 'depois']);
const chave = defineModel('chave', { type: String, default: '' });

const { t } = useI18n();
const RAIZ = 'ONBOARDING_TRAIL.COM_GUIA.CHAVE';
const texto = (nome, dados) => t(`${RAIZ}.${nome}`, dados || {});
const doPasso = nome => texto(`${props.passo}.${nome}`);

const ESCONDIDA = '•'.repeat(20);
const campo = ref(null);
const cola = () => props.passo === 'COLAR' && props.abriu;

// O segundo toque de quem clicou duas vezes para abrir o site cai em "Já entrei".
const DO_TOQUE_ANTERIOR = 400;
let abriuEm = 0;
const seguir = () => {
  if (Date.now() - abriuEm > DO_TOQUE_ANTERIOR) emit('seguir');
};

watch(
  () => [props.abriu, props.errada],
  async () => {
    abriuEm = Date.now();
    await nextTick();
    if (cola()) campo.value?.focus();
  }
);

// Colar pelo teclado do celular pede segurar o dedo no campo: aqui é um toque.
// O navegador não deixou ler, ou nada foi copiado: o cursor vai para o campo.
const colar = async () => {
  const copiado = await navigator.clipboard?.readText().catch(() => '');
  if (copiado?.trim()) {
    chave.value = copiado.trim();
    await nextTick();
    emit('conferir');
  } else campo.value?.focus();
};
</script>

<template>
  <div>
    <p class="mb-2 text-base font-semibold text-n-blue-11 max-md:baixa:mb-1">
      {{ texto('PASSO', { n: numero, total: PASSOS.length }) }}
    </p>
    <TituloDaCena>{{ doPasso('TITULO') }}</TituloDaCena>
    <div
      class="mt-6 grid gap-6 max-md:baixa:mt-4 max-md:baixa:gap-3 md:mt-8 md:grid-cols-[20rem_1fr] md:items-center md:gap-8 md:baixa:mt-4"
    >
      <FiguraDoSite
        :class="{ 'max-md:hidden': cola() }"
        :endereco="texto('SITE')"
        :botao="doPasso('ONDE')"
        :descricao="texto('FIGURA', { botao: doPasso('ONDE') })"
      />
      <div class="min-w-0">
        <I18nT
          :keypath="`${RAIZ}.${passo}.TEXTO`"
          tag="p"
          class="mb-0 text-base text-n-slate-12"
          scope="global"
        >
          <template #onde>
            <b class="font-semibold">{{ doPasso('ONDE') }}</b>
          </template>
          <template v-if="passo === 'COLAR'" #depois>
            <b class="font-semibold">{{ doPasso('DEPOIS') }}</b>
          </template>
        </I18nT>

        <div v-if="cola()" class="mt-4">
          <label
            for="chave-da-openai"
            class="mb-2 block text-base font-semibold text-n-slate-12"
          >
            {{ texto('COLAR.CAMPO') }}
          </label>
          <input
            v-if="conferindo"
            id="chave-da-openai"
            :value="ESCONDIDA"
            readonly
            class="reset-base !mb-0 h-12 w-full rounded-xl border border-solid border-n-slate-7 bg-n-solid-1 px-4 text-base text-n-slate-11"
          />
          <input
            v-else
            id="chave-da-openai"
            ref="campo"
            v-model="chave"
            type="text"
            autocomplete="off"
            autocapitalize="off"
            spellcheck="false"
            :placeholder="texto('COLAR.COLE')"
            :aria-invalid="errada"
            :aria-describedby="errada ? 'chave-errada' : undefined"
            class="reset-base !mb-0 h-12 w-full rounded-xl border border-solid bg-n-solid-1 px-4 text-base text-n-slate-12 placeholder:text-n-slate-11 focus:border-n-brand focus:outline-none focus:ring-1 focus:ring-n-brand"
            :class="errada ? 'border-n-ruby-9' : 'border-n-slate-7'"
            @keydown.enter="emit('conferir')"
          />
          <p
            v-if="errada"
            id="chave-errada"
            role="alert"
            class="mb-0 mt-1 text-sm text-n-ruby-11"
          >
            {{ texto('COLAR.ERRADA') }}
          </p>
        </div>

        <AcaoDaCena>
          <Button
            v-if="cola()"
            lg
            class="!rounded-xl font-semibold"
            icon="i-lucide-clipboard-paste"
            :label="texto('COLAR.BOTAO')"
            :is-loading="conferindo"
            @click="colar"
          />
          <Button
            v-else-if="abriu"
            lg
            class="!rounded-xl font-semibold"
            icon="i-lucide-arrow-right"
            trailing-icon
            :label="doPasso('FEITO')"
            @click="seguir"
          />
          <Button
            v-else
            lg
            class="!rounded-xl font-semibold"
            icon="i-lucide-external-link"
            trailing-icon
            :label="doPasso('ABRIR')"
            @click="emit('abrir')"
          />
        </AcaoDaCena>
      </div>
    </div>
    <p
      class="mb-0 mt-3 flex flex-wrap gap-x-6"
      :class="{ invisible: conferindo }"
    >
      <LinkDaCena
        v-if="abriu"
        :rotulo="texto('ABRIR_DE_NOVO')"
        @click="emit('abrir')"
      />
      <LinkDaCena :rotulo="texto('DEPOIS')" @click="emit('depois')" />
    </p>
  </div>
</template>
