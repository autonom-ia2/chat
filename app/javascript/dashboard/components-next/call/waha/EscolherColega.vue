<script setup>
// Escolha do colega que vai ficar com a ligação (#3512). Lista com toque de 44 px, sem <select>:
// a linha inteira é o botão que passa a ligação; "Falar antes" é a opção discreta da mesma linha.
// Quem está livre vem antes, com quem a Atribuição escolheria no topo.
// Abrir a lista não põe o cliente em espera: a pessoa segue falando enquanto escolhe.
// Com outra ligação na tela, a lista fica com o espaço que sobra, para não tapar os botões dela; em tela baixa, a
// explicação sai da vista para caber mais gente. Sem ninguém livre, a lista de ocupados sai (#4086).
import { computed, nextTick, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

const props = defineProps({
  // [{ id, nome, avatar, situacao: 'livre' | 'em_ligacao' | 'ocupado', sugerido }]
  colegas: { type: Array, default: () => [] },
  // A lista foi aberta com o cliente já na música (não está ouvindo quem atende).
  daEspera: { type: Boolean, default: false },
  // Com o microfone desligado, o cliente também não ouve.
  mudo: { type: Boolean, default: false },
  // O colega escolhido antes ficou ocupado: a lista volta com o aviso.
  ficouOcupado: { type: String, default: '' },
});

const emit = defineEmits(['passar', 'falarAntes', 'voltar']);

const { t } = useI18n();
const tx = (chave, valores) => t(`LIGACAO_NO_PAINEL.PASSAR.${chave}`, valores);

const livres = computed(() =>
  props.colegas
    .filter(c => c.situacao === 'livre')
    .sort((a, b) => Number(b.sugerido) - Number(a.sugerido))
);
const ocupados = computed(() =>
  props.colegas.filter(c => c.situacao !== 'livre')
);

// O aviso sai sozinho quando a atualização da lista devolve a pessoa para os livres.
const avisoDeOcupado = computed(
  () =>
    props.ficouOcupado &&
    livres.value.length > 0 &&
    !livres.value.some(c => c.nome === props.ficouOcupado)
);

const como = computed(() => {
  if (props.daEspera) return tx('COMO_DA_ESPERA');
  return props.mudo ? tx('COMO_MUDO') : tx('COMO');
});

// Ao abrir, o foco vai para o título (o botão que abriu a lista some).
const titulo = ref(null);
onMounted(() => nextTick(() => titulo.value?.focus()));
</script>

<template>
  <div class="flex flex-col gap-3 min-w-0">
    <div class="flex flex-col gap-1">
      <p
        ref="titulo"
        tabindex="-1"
        class="mb-0 text-base font-medium text-n-call-widget-text outline-none"
      >
        {{ tx('TITULO') }}
      </p>
      <p
        class="mb-0 text-sm text-n-call-widget-sub-text [@media(max-height:45rem)]:group-data-[duas]/ligacao:sr-only"
      >
        {{ como }}
      </p>
    </div>

    <div
      v-if="livres.length || ocupados.length"
      class="flex flex-col gap-1.5 max-h-80 group-data-[duas]/ligacao:max-h-[clamp(6.75rem,100dvh-var(--outra-ligacao,0px)-20rem,20rem)] [@media(max-height:45rem)]:group-data-[duas]/ligacao:max-h-[clamp(6.75rem,100dvh-var(--outra-ligacao,0px)-17rem,20rem)] overflow-y-auto -me-1 pe-1"
      :class="!livres.length && 'group-data-[duas]/ligacao:hidden'"
    >
      <!-- Numa linha só, no lugar de "Livres agora": a lista continua mostrando as mesmas pessoas. Sem ninguém livre,
           quem fala é o quadro de baixo -->
      <p
        v-if="avisoDeOcupado"
        class="mb-0 flex items-start gap-1.5 text-sm font-medium text-n-amber-11"
        role="alert"
      >
        <Icon icon="i-ph-warning-circle-bold" class="size-4 shrink-0 mt-0.5" />
        {{ tx('FICOU_OCUPADO', { nome: ficouOcupado }) }}
      </p>
      <p
        v-else-if="livres.length"
        class="mb-0 text-xs font-medium text-n-call-widget-sub-text"
      >
        {{ tx('LIVRES') }}
      </p>
      <ul class="mb-0 flex flex-col gap-1.5" role="list">
        <li
          v-for="colega in livres"
          :key="colega.id"
          class="flex items-center gap-1 rounded-xl bg-n-alpha-2 hover:bg-n-alpha-3 transition-colors"
        >
          <button
            type="button"
            class="flex flex-1 min-w-0 items-center gap-3 min-h-14 ps-2 pe-1 py-1.5 text-start rounded-xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-teal-9"
            :aria-label="tx('PASSAR_PARA', { nome: colega.nome })"
            @click="emit('passar', colega.id)"
          >
            <Avatar
              :src="colega.avatar"
              :name="colega.nome"
              :size="40"
              status="online"
              rounded-full
            />
            <span class="flex flex-col items-start min-w-0 flex-1 gap-0.5">
              <span
                class="max-w-full text-sm font-medium text-n-call-widget-text truncate"
              >
                {{ colega.nome }}
              </span>
              <span
                v-if="colega.sugerido"
                class="px-1.5 rounded-md bg-n-teal-3 text-xs font-medium leading-5 text-n-teal-11"
              >
                {{ tx('SUGERIDO') }}
              </span>
            </span>
            <Icon
              icon="i-ph-arrow-right-bold"
              class="size-5 shrink-0 text-n-teal-11"
            />
          </button>
          <NextButton
            :label="tx('FALAR_ANTES')"
            slate
            ghost
            sm
            class="!h-11 shrink-0 me-1"
            @click="emit('falarAntes', colega.id)"
          />
        </li>
      </ul>

      <p
        v-if="ocupados.length"
        class="mb-0 pt-2 text-xs font-medium text-n-call-widget-sub-text"
      >
        {{ tx('OCUPADOS') }}
      </p>
      <ul v-if="ocupados.length" class="mb-0 flex flex-col" role="list">
        <li
          v-for="colega in ocupados"
          :key="colega.id"
          class="flex items-center gap-3 min-h-14 px-2 py-1.5"
        >
          <span class="opacity-50">
            <Avatar
              :src="colega.avatar"
              :name="colega.nome"
              :size="40"
              status="busy"
              rounded-full
            />
          </span>
          <span class="flex flex-col min-w-0 flex-1">
            <span class="text-sm text-n-call-widget-text truncate">
              {{ colega.nome }}
            </span>
            <span class="text-sm text-n-call-widget-sub-text">
              {{
                colega.situacao === 'em_ligacao'
                  ? tx('EM_LIGACAO')
                  : tx('INDISPONIVEL')
              }}
            </span>
          </span>
        </li>
      </ul>
    </div>

    <div
      v-if="!livres.length"
      class="flex gap-3 p-3 rounded-xl outline outline-1 bg-n-alpha-2 outline-n-alpha-3 text-n-slate-12"
      role="status"
    >
      <Icon icon="i-ph-users-three-bold" class="size-5 shrink-0 mt-0.5" />
      <div class="min-w-0 flex-1 flex flex-col gap-1">
        <p class="mb-0 text-sm font-semibold">{{ tx('NINGUEM_TITULO') }}</p>
        <p class="mb-0 text-sm text-n-slate-12">
          {{ daEspera ? tx('NINGUEM_TEXTO_DA_ESPERA') : tx('NINGUEM_TEXTO') }}
        </p>
      </div>
    </div>

    <NextButton
      :label="
        livres.length || daEspera ? tx('VOLTAR') : tx('CONTINUAR_COM_O_CLIENTE')
      "
      :icon="
        livres.length || daEspera ? 'i-ph-arrow-left-bold' : 'i-ph-phone-bold'
      "
      :color="livres.length || daEspera ? 'slate' : 'teal'"
      :variant="livres.length || daEspera ? 'faded' : 'solid'"
      lg
      class="!h-11"
      @click="emit('voltar')"
    />
  </div>
</template>
