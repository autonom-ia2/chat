<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { OnClickOutside } from '@vueuse/components';
import Button from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { cpfEnquantoDigita } from '../../meusSeguros/cpf';

// #4145 — "Mandar seguros para Marina": um toque manda o link da página com os
// seguros da pessoa. À vista ficam o botão e o que aconteceu com o último link;
// cancelar é raro e mora no menu. Falta um dado para a página conferir quem
// abre? Pede o CPF aqui mesmo e manda em seguida.
const props = defineProps({
  nome: { type: String, default: '' },
  // Nem a conversa nem o modelo aprovado servem agora: a mensagem pronta abre
  // no WhatsApp de quem atende. Diz por quê: 'fora_da_janela' | 'sem_conversa'.
  peloMeu: { type: String, default: '' },
  faltaDado: { type: Boolean, default: false },
  // { como: 'criado' | 'enviado' | 'aberto', quando } do link que vale. Criado:
  // a mensagem abriu no WhatsApp de quem atende, e ninguém sabe se saiu.
  ultimo: { type: Object, default: null },
  mandando: { type: Boolean, default: false },
  cpfInvalido: { type: Boolean, default: false },
  largo: { type: Boolean, default: false },
});
const emit = defineEmits(['mandar', 'cancelar']);

const { t } = useI18n();
const tm = (chave, valores) => t(`MEUS_SEGUROS_ENVIO.${chave}`, valores);
const comNome = (chave, valores) =>
  props.nome
    ? tm(chave, { nome: props.nome, ...valores })
    : tm(`${chave}_SEM_NOME`, valores);

const pedindoCpf = ref(false);
const cpf = ref('');
const menuAberto = ref(false);

const icone = computed(() =>
  props.peloMeu ? 'i-ri-whatsapp-line' : 'i-lucide-send'
);
const rotulo = computed(() => {
  if (props.mandando) return tm('MANDANDO');
  // "De novo" só quando se sabe que o link chegou a sair.
  if (props.ultimo && props.ultimo.como !== 'criado')
    return tm('MANDAR_DE_NOVO');
  return props.peloMeu ? tm('PELO_MEU') : comNome('MANDAR');
});
const explica = computed(() => {
  if (props.peloMeu === 'fora_da_janela') return comNome('FORA_DA_JANELA');
  if (props.peloMeu) return tm('SEM_CONVERSA');
  return props.ultimo ? '' : tm('O_QUE_E');
});
const estado = computed(() => {
  if (!props.ultimo) return '';
  const { como, quando } = props.ultimo;
  return como === 'aberto'
    ? comNome('ABERTO', { quando })
    : tm(como.toUpperCase(), { quando });
});
const itens = computed(() => [
  {
    label: tm('CANCELAR'),
    action: 'cancelar',
    value: 'cancelar',
    icon: 'i-lucide-link-2-off',
  },
]);

const tocar = () => {
  if (props.faltaDado) pedindoCpf.value = true;
  else emit('mandar', {});
};
const digitar = valor => {
  cpf.value = cpfEnquantoDigita(valor);
};
const cancelar = () => {
  menuAberto.value = false;
  emit('cancelar');
};
// O CPF foi guardado: volta ao botão, com o link já mandado.
watch(
  () => props.faltaDado,
  falta => {
    if (!falta) pedindoCpf.value = false;
  }
);
</script>

<template>
  <form
    v-if="pedindoCpf"
    data-meus-seguros="falta-cpf"
    class="flex flex-col gap-6 p-3 border rounded-xl border-n-weak bg-n-alpha-1"
    :class="{ 'sm:p-4': largo }"
    novalidate
    @submit.prevent="emit('mandar', { cpf })"
  >
    <div class="flex flex-col gap-1" :class="{ 'sm:max-w-md': largo }">
      <Input
        autofocus
        custom-input-class="!h-12 !text-base"
        inputmode="numeric"
        autocomplete="off"
        placeholder="000.000.000-00"
        :model-value="cpf"
        :label="comNome('FALTA.TITULO')"
        :message-type="cpfInvalido ? 'error' : 'info'"
        @update:model-value="digitar"
      />
      <p
        class="m-0 text-sm"
        :class="cpfInvalido ? 'text-n-ruby-11' : 'text-n-slate-11'"
        :role="cpfInvalido ? 'alert' : undefined"
      >
        {{ cpfInvalido ? tm('FALTA.INVALIDO') : comNome('FALTA.PARA_QUE') }}
      </p>
    </div>
    <div class="flex flex-col gap-3" :class="{ 'sm:flex-row': largo }">
      <Button
        type="submit"
        size="lg"
        class="w-full"
        :class="{ 'sm:w-auto': largo }"
        :icon="icone"
        :label="mandando ? tm('MANDANDO') : tm('FALTA.MANDAR')"
        :disabled="mandando || !cpf"
      />
      <Button
        slate
        ghost
        size="lg"
        type="button"
        class="w-full"
        :class="{ 'sm:w-auto': largo }"
        :label="tm('FALTA.AGORA_NAO')"
        @click="pedindoCpf = false"
      />
    </div>
  </form>
  <div v-else data-meus-seguros="mandar" class="flex flex-col gap-2">
    <div v-if="ultimo" class="flex items-center justify-between gap-2">
      <span
        data-meus-seguros="estado"
        class="inline-flex items-center gap-2 text-sm font-medium text-n-slate-12"
      >
        <span
          class="size-4 shrink-0"
          :class="
            ultimo.como === 'aberto'
              ? 'i-lucide-check-check text-n-teal-11'
              : [
                  ultimo.como === 'criado'
                    ? 'i-lucide-message-square'
                    : 'i-lucide-check',
                  'text-n-slate-11',
                ]
          "
          aria-hidden="true"
        />
        {{ estado }}
      </span>
      <OnClickOutside class="relative shrink-0" @trigger="menuAberto = false">
        <Button
          slate
          ghost
          class="!size-11"
          icon="i-lucide-ellipsis-vertical"
          :aria-label="tm('MAIS')"
          :aria-expanded="menuAberto"
          @click="menuAberto = !menuAberto"
          @keydown.esc="menuAberto = false"
        />
        <DropdownMenu
          v-if="menuAberto"
          class="absolute z-20 mt-1 min-w-44 end-0 top-full"
          :menu-items="itens"
          @action="cancelar"
        />
      </OnClickOutside>
    </div>
    <div
      class="flex gap-2"
      :class="largo ? 'flex-wrap items-center sm:gap-4' : 'flex-col'"
    >
      <Button
        :color="ultimo ? 'slate' : 'blue'"
        :variant="ultimo ? 'faded' : 'solid'"
        size="lg"
        :class="largo ? 'w-full sm:w-auto' : 'w-full'"
        :icon="icone"
        :label="rotulo"
        :disabled="mandando"
        @click="tocar"
      />
      <p v-if="explica" class="flex-1 m-0 text-sm text-n-slate-11 min-w-48">
        {{ explica }}
      </p>
    </div>
  </div>
</template>
