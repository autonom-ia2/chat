<script setup>
import { computed } from 'vue';
import { useAlert } from 'dashboard/composables';
import { useI18n } from 'vue-i18n';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import CanaisHeroi from 'dashboard/routes/dashboard/settings/inbox/canais/CanaisHeroi.vue';
import ChaveDaParte from 'dashboard/routes/dashboard/settings/inbox/canal/partes/ChaveDaParte.vue';
import { AVISOS } from './useAvisosDaVenda';

// Vender na conversa (#4010): o que a dona recebe e onde. Vem tudo ligado, e cada toque já vale. A escolha é da pessoa e serve para todos os
// posts dela.
const props = defineProps({
  nome: { type: String, required: true },
  // O useAvisosDaVenda, já aberto (reactive).
  avisos: { type: Object, required: true },
});
const emit = defineEmits(['onde']);
const { t } = useI18n();
const KEY = 'META_ADS_COMMENTS_AI.VENDA.AVISOS';
const quantos = computed(() => props.avisos.ligados.length);
const telefone = computed(() => props.avisos.avisos?.phone);
const alternar = async aviso => {
  if (props.avisos.guardando) return;
  const falha = await props.avisos.guardar({
    [aviso]: !props.avisos.avisos[aviso],
  });
  if (falha) useAlert(t(`${KEY}.NAO_GUARDOU`));
};
</script>

<template>
  <div class="contents">
    <CanaisHeroi
      compacto
      data-venda-avisos
      :frase="$t(`${KEY}.TITULO`, { nome })"
      :rotulo="$t(`${KEY}.ROTULO`)"
    >
      <template #logo>
        <span
          class="grid size-9 shrink-0 place-items-center rounded-lg bg-white/10 text-white"
          aria-hidden="true"
        >
          <span class="i-lucide-bell-ring size-5" />
        </span>
      </template>
    </CanaisHeroi>
    <div v-if="avisos.avisos" class="flex flex-col gap-2">
      <section
        :aria-label="$t(`${KEY}.NOME`)"
        class="flex flex-col divide-x-0 divide-y divide-solid divide-n-weak rounded-2xl bg-n-solid-1 px-4 ring-1 ring-inset ring-n-weak md:px-6"
      >
        <!-- A linha inteira liga e desliga; a chave é o botão de verdade, para o teclado e o leitor de tela. -->
        <div
          v-for="aviso in AVISOS"
          :key="aviso"
          class="flex min-h-16 cursor-pointer items-center gap-4 py-2"
          @click="alternar(aviso)"
        >
          <span
            :id="`aviso-${aviso}`"
            class="min-w-0 flex-1 text-base font-medium leading-6 text-n-slate-12"
          >
            {{ $t(`${KEY}.${aviso.toUpperCase()}`, { nome }) }}
          </span>
          <ChaveDaParte
            class="border-0 bg-transparent p-0"
            :data-venda-aviso-chave="aviso"
            :ligada="avisos.avisos[aviso]"
            :rotulo-id="`aviso-${aviso}`"
            @click.stop
            @update:ligada="alternar(aviso)"
          />
        </div>
      </section>
      <p
        v-if="quantos < AVISOS.length"
        role="status"
        class="m-0 px-4 text-base leading-6 text-n-slate-11 md:px-6"
      >
        {{ $t(`${KEY}.SEM_AVISO`) }}
      </p>
    </div>
    <button
      v-if="quantos && avisos.daParaEscolher"
      type="button"
      data-venda-onde
      class="flex min-h-16 w-full items-center gap-4 rounded-2xl border-0 bg-n-solid-1 px-4 py-3 text-start ring-1 ring-inset ring-n-weak transition hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 md:px-6"
      @click="emit('onde')"
    >
      <span
        class="i-lucide-message-circle size-5 shrink-0 text-n-slate-11"
        aria-hidden="true"
      />
      <span
        class="flex min-w-0 flex-1 flex-col gap-1 md:flex-row md:items-center md:justify-between md:gap-4"
      >
        <span class="text-base font-medium leading-6 text-n-slate-12">
          {{ $t(`${KEY}.${telefone ? 'ONDE' : 'ONDE_APARELHO'}`) }}
        </span>
        <span class="text-base leading-6 text-n-slate-11">
          <template v-if="telefone">{{ telefoneNoTexto(telefone) }}</template>
          <template v-else>
            {{
              avisos.temOnde
                ? $t(`${KEY}.NO_APARELHO`)
                : $t('META_ADS_COMMENTS_AI.VENDA.AJUSTES.ESCOLHER')
            }}
          </template>
        </span>
      </span>
      <span
        class="i-lucide-chevron-right size-5 shrink-0 text-n-slate-11"
        aria-hidden="true"
      />
    </button>
  </div>
</template>
