<script setup>
// #3614 — um canal na lista: a linha inteira abre o canal (um link só, sem botão dentro); o "Mais opções" (⋯) fica ao lado,
// fora do link, com o apagar. Teclado do menu no padrão WAI-ARIA: Enter/Espaço/↓ abrem e focam o primeiro item, ↑/↓ andam,
// Esc fecha e volta o foco ao botão.
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { OnClickOutside } from '@vueuse/components';
import IconeDoCanal from './IconeDoCanal.vue';
import { SELOS, nomeEEndereco, tipoDoCanal } from './estadoDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
  estado: { type: String, required: true },
  podeApagar: { type: Boolean, default: false },
});

const emit = defineEmits(['apagar']);

const { t } = useI18n();

const exibicao = computed(() => nomeEEndereco(props.caixa));
const tipo = computed(() =>
  t(`CANAIS_DE_ATENDIMENTO.TIPO.${tipoDoCanal(props.caixa)}`)
);
const selo = computed(() => SELOS[props.estado]);

const aberto = ref(false);
const botaoRef = ref(null);
const menuRef = ref(null);

const itens = () => [
  ...(menuRef.value?.querySelectorAll('[role="menuitem"]') || []),
];

const abrir = async () => {
  aberto.value = true;
  await nextTick();
  itens()[0]?.focus();
};
const fechar = ({ devolverFoco = true } = {}) => {
  if (!aberto.value) return;
  aberto.value = false;
  if (devolverFoco) botaoRef.value?.focus();
};
const alternar = () => (aberto.value ? fechar() : abrir());

const andar = passo => {
  const lista = itens();
  if (!lista.length) return;
  const atual = lista.indexOf(document.activeElement);
  lista[(atual + passo + lista.length) % lista.length].focus();
};

const apagar = () => {
  fechar({ devolverFoco: false });
  emit('apagar', props.caixa);
};
</script>

<template>
  <li
    class="relative flex items-center gap-1 transition-colors hover:bg-n-alpha-1 focus-within:bg-n-alpha-1"
    :data-canal="caixa.id"
  >
    <router-link
      data-abrir
      :to="{ name: 'settings_inbox_show', params: { inboxId: caixa.id } }"
      class="flex items-center flex-1 min-w-0 gap-4 px-4 py-3 rounded-xl min-h-[4.5rem] focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
    >
      <IconeDoCanal :caixa="caixa" />
      <span class="flex flex-col flex-1 min-w-0 gap-0.5">
        <bdi
          dir="auto"
          class="text-base font-semibold truncate text-n-slate-12"
          :title="exibicao.nome"
          data-nome
        >
          {{ exibicao.nome }}
        </bdi>
        <span
          class="flex flex-wrap items-center min-w-0 gap-x-1.5 text-sm text-n-slate-11"
        >
          <span class="shrink-0" data-tipo>{{ tipo }}</span>
          <template v-if="exibicao.endereco">
            <span
              class="hidden sm:block i-lucide-dot size-4 shrink-0"
              aria-hidden="true"
            />
            <bdi
              dir="auto"
              class="truncate basis-full sm:basis-auto"
              data-endereco
            >
              {{ exibicao.endereco }}
            </bdi>
          </template>
        </span>
        <span
          class="inline-flex sm:hidden self-start items-center gap-1.5 px-2.5 py-1 mt-1 text-xs font-semibold rounded-full"
          :class="selo.tom"
        >
          <span class="size-3.5" :class="selo.icone" aria-hidden="true" />
          {{ $t(`CANAIS_DE_ATENDIMENTO.SELO.${selo.chave}`) }}
        </span>
      </span>
      <span
        class="hidden sm:inline-flex items-center gap-1.5 px-2.5 py-1 text-xs font-semibold rounded-full shrink-0"
        :class="selo.tom"
        :data-selo="estado"
      >
        <span class="size-3.5" :class="selo.icone" aria-hidden="true" />
        {{ $t(`CANAIS_DE_ATENDIMENTO.SELO.${selo.chave}`) }}
      </span>
      <span
        class="hidden sm:block i-lucide-chevron-right size-5 shrink-0 text-n-slate-10 rtl:rotate-180"
        aria-hidden="true"
      />
    </router-link>
    <OnClickOutside
      v-if="podeApagar"
      class="relative shrink-0 me-2"
      @trigger="fechar({ devolverFoco: false })"
    >
      <button
        ref="botaoRef"
        type="button"
        data-mais-opcoes
        aria-haspopup="menu"
        :aria-expanded="aberto"
        :aria-controls="`mais-opcoes-${caixa.id}`"
        :aria-label="
          $t('CANAIS_DE_ATENDIMENTO.LINHA.MAIS_OPCOES', {
            nome: exibicao.nome,
          })
        "
        class="grid rounded-xl size-11 place-items-center text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        @click="alternar"
        @keydown.down.prevent="abrir"
        @keydown.esc="fechar()"
      >
        <span class="i-lucide-ellipsis size-5" aria-hidden="true" />
      </button>
      <div
        v-if="aberto"
        :id="`mais-opcoes-${caixa.id}`"
        ref="menuRef"
        role="menu"
        class="absolute z-30 p-1 mt-1 border shadow-lg end-0 top-full min-w-[12rem] rounded-xl border-n-weak bg-n-solid-1"
        @keydown.esc.prevent="fechar()"
        @keydown.down.prevent="andar(1)"
        @keydown.up.prevent="andar(-1)"
        @keydown.tab="fechar({ devolverFoco: false })"
      >
        <button
          type="button"
          role="menuitem"
          data-apagar
          class="flex items-center w-full gap-3 px-3 text-sm font-medium rounded-lg min-h-11 text-start text-n-ruby-11 hover:bg-n-ruby-2 focus-visible:bg-n-ruby-2 focus-visible:outline-none"
          @click="apagar"
        >
          <span class="i-lucide-trash-2 size-4" aria-hidden="true" />
          {{ $t('CANAIS_DE_ATENDIMENTO.LINHA.APAGAR') }}
        </button>
      </div>
    </OnClickOutside>
  </li>
</template>
