<script setup>
// #3911 — a escolha da Página do Facebook, em cartões com a bolinha de escolher (o rádio do navegador por baixo: as setas
// e o espaço já funcionam). A Página que já é canal não some: aparece com "Abrir o canal". Com uma Página livre, ela já vem
// marcada; com uma Página só, a tela confirma em vez de oferecer uma escolha falsa. Muitas Páginas ganham a busca.
import { computed, ref, useId, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import MostrarMais from './MostrarMais.vue';
import { useMapGetter } from 'dashboard/composables/store';

const props = defineProps({
  // { id, name, jaCanal, canal }: `canal` é o endereço do canal desta conta, quando a pessoa pode vê-lo.
  paginas: { type: Array, required: true },
  // O id da Página que outra pessoa acabou de conectar, enquanto esta escolhia: a tela diz isso e leva ao canal, e as
  // outras Páginas só aparecem se a pessoa quiser mais uma.
  acabouDeEntrar: { type: String, default: '' },
});
const emit = defineEmits(['conectar', 'entrarDeNovo', 'outra']);

const { t } = useI18n();
const tf = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CONECTAR_META.FACEBOOK.ESCOLHER.${chave}`, valores);

const MUITAS = 8;
const livres = computed(() => props.paginas.filter(pagina => !pagina.jaCanal));
const recem = computed(() =>
  props.paginas.find(pagina => pagina.id === props.acabouDeEntrar)
);
// O administrador vê todos os canais: sem o endereço, a lista só ainda não veio. Os outros precisam saber quem abre.
const papel = useMapGetter('getCurrentRole');
const admin = computed(() => papel.value === 'administrator');
const soUma = computed(
  () => props.paginas.length === 1 && livres.value.length === 1
);
const marcada = ref('');
const escolhida = computed(() =>
  livres.value.length === 1
    ? livres.value[0]
    : livres.value.find(pagina => pagina.id === marcada.value)
);

const rotuloDaAjuda = computed(() => {
  if (!livres.value.length) return tf('QUER_OUTRA');
  return soUma.value ? tf('NAO_E_ESTA') : tf('NAO_ACHOU');
});

const procurada = ref('');
const campo = useTemplateRef('campo');
const limpar = () => {
  procurada.value = '';
  campo.value?.focus();
};
// Sem acento e sem maiúscula: "cafe" acha "Café".
const simples = texto =>
  [...String(texto).normalize('NFD')]
    .filter(letra => letra < '̀' || letra > 'ͯ')
    .join('')
    .toLowerCase();
const achadas = computed(() =>
  props.paginas.filter(pagina =>
    simples(pagina.name).includes(simples(procurada.value.trim()))
  )
);
// A marcada continua na lista, mesmo fora da busca: o botão nunca conecta uma Página que não está à vista.
const naTela = computed(() =>
  props.paginas.filter(
    pagina =>
      achadas.value.includes(pagina) || pagina.id === escolhida.value?.id
  )
);

// Com muitas Páginas, a busca aparece e o botão acompanha a rolagem, como em Quem atende. O `scroll-mb` de cada opção é a
// altura dele: quem anda pelo teclado não para numa Página escondida atrás do botão.
const muitas = computed(() => props.paginas.length > MUITAS);
const idCampo = useId();
const grupo = useId();
const idTitulo = useId();
const tentou = ref(false);
const conectar = () => {
  tentou.value = true;
  if (escolhida.value) emit('conectar', escolhida.value);
};
</script>

<template>
  <form
    data-escolher-pagina
    novalidate
    class="flex flex-col gap-6"
    @submit.prevent="conectar"
  >
    <AvisoDaJornada
      v-if="recem"
      data-acabou-de-entrar
      tom="verde"
      :titulo="tf('JA_ATENDE', { pagina: recem.name })"
      :texto="tf('JA_ATENDE_TEXTO')"
    >
      <template v-if="recem.canal || livres.length" #acoes>
        <BotaoDaJornada
          v-if="recem.canal"
          data-abrir-o-canal
          seta
          :para="recem.canal"
          :rotulo="tf('ABRIR_O_CANAL')"
        />
        <BotaoDaJornada
          v-if="livres.length"
          data-outra
          :secundario="!!recem.canal"
          :rotulo="tf('CONECTAR_OUTRA')"
          @click="emit('outra')"
        />
      </template>
    </AvisoDaJornada>

    <AvisoDaJornada
      v-else-if="!livres.length"
      data-todas
      class="sm:!items-center"
      tom="azul"
      icone="i-lucide-info"
      :titulo="
        paginas.length === 1
          ? tf('JA_ATENDE', { pagina: paginas[0].name })
          : tf('TODAS')
      "
    />
    <div v-else class="flex flex-col gap-1.5">
      <h2
        :id="idTitulo"
        data-foco
        tabindex="-1"
        class="m-0 text-2xl font-semibold tracking-tight outline-none text-n-slate-12 text-balance"
      >
        {{ soUma ? tf('UMA') : tf('QUAL') }}
      </h2>
      <p class="m-0 text-base leading-relaxed text-n-slate-11">
        {{ soUma ? tf('UMA_APOIO') : tf('QUAL_APOIO') }}
      </p>
    </div>

    <div v-if="!recem && muitas" class="flex flex-col gap-1.5">
      <label :for="idCampo" class="text-base font-semibold text-n-slate-12">
        {{ tf('PROCURAR') }}
      </label>
      <div class="relative">
        <input
          :id="idCampo"
          ref="campo"
          v-model="procurada"
          data-procurar
          type="search"
          autocomplete="off"
          class="w-full h-12 ps-4 pe-12 m-0 text-base font-normal border border-solid outline-none reset-base rounded-xl border-n-slate-9 bg-n-solid-1 text-n-slate-12 focus:border-n-brand focus:ring-1 focus:ring-n-brand [&::-webkit-search-cancel-button]:hidden"
          @keydown.enter.prevent
        />
        <button
          v-if="procurada"
          type="button"
          data-limpar-a-busca
          :aria-label="tf('LIMPAR')"
          class="absolute inset-y-0 grid my-auto rounded-lg end-0.5 place-items-center size-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="limpar"
        >
          <span class="i-lucide-x size-5" aria-hidden="true" />
        </button>
      </div>
    </div>

    <div
      v-if="!recem"
      data-paginas
      :role="livres.length && !soUma ? 'radiogroup' : undefined"
      :aria-labelledby="livres.length && !soUma ? idTitulo : undefined"
      class="flex flex-col gap-2"
    >
      <template v-for="pagina in naTela" :key="pagina.id">
        <div
          v-if="pagina.jaCanal"
          data-ja-canal
          class="flex items-center gap-4 px-4 py-3 min-h-16 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak"
        >
          <Avatar :name="pagina.name" :size="40" rounded-full />
          <span
            class="flex flex-col flex-1 min-w-0 sm:flex-row sm:items-center sm:gap-4"
          >
            <span class="flex flex-col flex-1 min-w-0">
              <span class="text-base font-semibold break-words text-n-slate-12">
                {{ pagina.name }}
              </span>
              <!-- Com todas conectadas, o aviso de cima já disse: aqui, só na Página sem o link. -->
              <span
                v-if="livres.length || !pagina.canal"
                class="text-sm text-n-slate-11"
              >
                {{ tf('JA_CANAL') }}
              </span>
              <span
                v-if="!pagina.canal && !admin"
                data-quem-abre
                class="text-sm text-n-slate-11"
              >
                {{ tf('QUEM_ABRE') }}
              </span>
            </span>
            <router-link
              v-if="pagina.canal"
              :to="pagina.canal"
              data-abrir-o-canal
              :class="muitas && 'scroll-mb-32'"
              :aria-label="tf('ABRIR_O_CANAL_DE', { pagina: pagina.name })"
              class="inline-flex items-center self-start px-1 -ms-1 text-base font-semibold underline rounded-lg sm:self-center min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            >
              {{ tf('ABRIR_O_CANAL') }}
            </router-link>
          </span>
        </div>
        <div
          v-else-if="soUma"
          data-pagina
          class="flex items-center gap-4 px-4 py-3 min-h-16 rounded-2xl bg-n-blue-2 ring-1 ring-inset ring-n-blue-7"
        >
          <Avatar :name="pagina.name" :size="40" rounded-full />
          <span
            class="text-lg font-semibold break-words min-w-0 text-n-slate-12"
          >
            {{ pagina.name }}
          </span>
        </div>
        <!-- `relative`: prende a bolinha do navegador (sr-only) ao cartão. Solta, o foco rola a moldura, e não a lista. -->
        <label
          v-else
          data-pagina
          class="relative flex items-center gap-4 px-4 py-3 cursor-pointer min-h-16 rounded-2xl ring-1 ring-inset has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
          :class="
            escolhida?.id === pagina.id
              ? 'bg-n-blue-2 ring-n-blue-7'
              : 'bg-n-solid-1 ring-n-slate-6 hover:ring-n-slate-8'
          "
        >
          <input
            type="radio"
            :name="grupo"
            :value="pagina.id"
            :checked="escolhida?.id === pagina.id"
            class="sr-only"
            :class="muitas && 'scroll-mb-32'"
            @change="marcada = pagina.id"
          />
          <span
            class="grid rounded-full shrink-0 place-items-center size-6 ring-2 ring-inset"
            :class="
              escolhida?.id === pagina.id ? 'ring-n-brand' : 'ring-n-slate-9'
            "
            aria-hidden="true"
          >
            <span
              v-if="escolhida?.id === pagina.id"
              class="rounded-full size-3 bg-n-brand"
            />
          </span>
          <Avatar :name="pagina.name" :size="40" rounded-full />
          <span
            class="text-base font-semibold break-words min-w-0 text-n-slate-12"
          >
            {{ pagina.name }}
          </span>
        </label>
      </template>
      <p
        v-if="!achadas.length"
        data-nao-achou-na-busca
        role="status"
        class="m-0 text-base text-n-slate-11"
      >
        {{ tf('BUSCA_VAZIA') }}
      </p>
    </div>

    <template v-if="livres.length && !recem">
      <p class="m-0 text-base leading-relaxed text-n-slate-11">
        {{ tf('NOME') }}
      </p>
      <div
        data-barra-de-conectar
        class="flex flex-col gap-3"
        :class="
          muitas &&
          'sticky bottom-0 z-10 py-4 border-t border-n-weak bg-n-solid-1'
        "
      >
        <p
          v-if="tentou && !escolhida"
          role="alert"
          data-falta-escolher
          class="flex items-start gap-2 m-0 text-base font-semibold text-n-ruby-11"
        >
          <span
            class="i-lucide-circle-alert size-5 shrink-0 mt-0.5"
            aria-hidden="true"
          />
          {{ tf('FALTA_ESCOLHER') }}
        </p>
        <div class="flex flex-col sm:flex-row">
          <BotaoDaJornada
            data-conectar-a-pagina
            tipo="submit"
            :rotulo="
              escolhida
                ? tf('CONECTAR', { pagina: escolhida.name })
                : tf('CONECTAR_SEM_NOME')
            "
          />
        </div>
      </div>
    </template>

    <MostrarMais
      v-if="!recem || !livres.length"
      data-nao-achou
      :rotulo="rotuloDaAjuda"
      :aberta="!livres.length"
    >
      <p class="m-0 text-base leading-relaxed text-n-slate-12">
        {{ tf('SO_APARECEM') }}
      </p>
      <ul
        class="flex flex-col gap-2 p-0 m-0 text-base leading-relaxed list-disc ps-6 text-n-slate-12"
      >
        <li>
          <strong class="font-semibold">{{ tf('ESQUECEU') }}</strong>
          {{ tf('ESQUECEU_TEXTO') }}
        </li>
        <li>
          <strong class="font-semibold">{{ tf('DE_OUTRA_PESSOA') }}</strong>
          {{ tf('DE_OUTRA_PESSOA_TEXTO') }}
        </li>
      </ul>
      <div class="flex flex-col mt-1 sm:flex-row">
        <BotaoDaJornada
          data-entrar-de-novo
          secundario
          icone="i-ri-facebook-circle-fill"
          :rotulo="t('CONECTAR_META.FACEBOOK.ENTRAR_DE_NOVO')"
          @click="emit('entrarDeNovo')"
        />
      </div>
    </MostrarMais>
  </form>
</template>
