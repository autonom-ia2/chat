<script setup>
import { computed, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { diasDoDestaque, textoDoDestaque } from './destaqueNoMenu';

// #3719 PR 4 — o cartão "Destaque no menu" (ver destaqueNoMenu.js). O título, o texto e o botão são os que o Rodrigo
// escreveu no aviso da plataforma; o botão leva à oferta do agente, e o X esconde só para esta pessoa.
const props = defineProps({
  destaque: { type: Object, required: true },
  destino: { type: [Object, String], required: true },
  tema: { type: Object, required: true },
});

const emit = defineEmits(['fechar', 'navegou']);

const { t } = useI18n();
const idDoTitulo = `destaque-${useId()}`;
const texto = computed(() => textoDoDestaque(props.destaque));
// Na linha compacta (tela baixa), o "grátis" é o que puxa o toque: aparece debaixo do título (#3912 PR 4).
const dias = computed(() => diasDoDestaque(props.destaque));
</script>

<!-- Tela baixa (até 960 px de altura, inclusive a gaveta do celular): o cartão vira uma linha só, "Novo · título ›",
     inteira um link, para não esconder a lista do menu. Tela alta: o cartão completo. -->
<template>
  <section
    data-destaque-no-menu
    :aria-labelledby="idDoTitulo"
    class="relative z-10 shrink-0 mx-3 mt-2 mb-2 rounded-2xl border"
    :class="tema.cartao"
  >
    <div class="grid gap-2 p-3.5 [@media(max-height:960px)]:hidden">
      <div class="flex items-start justify-between gap-2">
        <span
          class="rounded-full px-2 py-0.5 text-xs font-semibold leading-4"
          :class="tema.pilulaVerde"
        >
          {{ t('FORK_SIDEBAR.DESTAQUE.NOVO') }}
        </span>
        <button
          type="button"
          data-fechar-destaque
          class="grid -mt-2.5 -me-2.5 size-11 shrink-0 place-items-center rounded-xl transition-colors duration-150 motion-reduce:transition-none"
          :class="[tema.foco, tema.cartaoFechar]"
          :aria-label="t('FORK_SIDEBAR.DESTAQUE.FECHAR')"
          @click="emit('fechar', destaque.id)"
        >
          <span class="i-lucide-x size-4" aria-hidden="true" />
        </button>
      </div>
      <h2
        :id="idDoTitulo"
        class="m-0 -mt-1 text-[0.9375rem] font-semibold leading-5"
        :class="tema.cartaoTitulo"
      >
        {{ destaque.title }}
      </h2>
      <p v-if="texto" class="m-0 text-sm leading-5" :class="tema.cartaoTexto">
        {{ texto }}
      </p>
      <RouterLink v-slot="{ href, navigate }" :to="destino" custom>
        <a
          :href="href"
          data-destaque-botao
          class="grid mt-1 px-3 text-[0.9375rem] font-semibold rounded-xl min-h-11 place-items-center transition-colors duration-150 motion-reduce:transition-none"
          :class="[tema.foco, tema.cartaoBotao]"
          @click="
            navigate($event);
            emit('navegou');
          "
        >
          {{ destaque.botao }}
        </a>
      </RouterLink>
    </div>
    <div
      data-destaque-compacto
      class="hidden items-center gap-1 ps-1 pe-1 [@media(max-height:960px)]:flex"
    >
      <RouterLink v-slot="{ href, navigate }" :to="destino" custom>
        <a
          :href="href"
          class="flex flex-1 min-w-0 items-center gap-2 ps-2 min-h-11 rounded-xl transition-colors duration-150 motion-reduce:transition-none"
          :class="[tema.foco, tema.cartaoFechar]"
          @click="
            navigate($event);
            emit('navegou');
          "
        >
          <!-- O título inteiro em até duas linhas: cortado em "Cote segu…" não diz o que é oferecido. -->
          <span
            class="i-lucide-sparkles size-4 shrink-0"
            :class="tema.cartaoIcone"
            aria-hidden="true"
          />
          <span class="sr-only">{{ t('FORK_SIDEBAR.DESTAQUE.NOVO') }}</span>
          <span class="flex flex-col flex-1 min-w-0 py-1.5">
            <span
              class="line-clamp-2 text-sm font-semibold leading-5"
              :class="tema.cartaoTitulo"
            >
              {{ destaque.title }}
            </span>
            <span
              v-if="dias > 0"
              data-destaque-dias
              class="text-xs leading-4"
              :class="tema.cartaoTexto"
            >
              {{ t('FORK_SIDEBAR.DESTAQUE.DIAS_GRATIS', { dias }, dias) }}
            </span>
          </span>
          <span
            class="i-lucide-chevron-right size-4 shrink-0"
            aria-hidden="true"
          />
        </a>
      </RouterLink>
      <button
        type="button"
        data-fechar-destaque
        class="grid size-11 shrink-0 place-items-center rounded-xl transition-colors duration-150 motion-reduce:transition-none"
        :class="[tema.foco, tema.cartaoFechar]"
        :aria-label="t('FORK_SIDEBAR.DESTAQUE.FECHAR')"
        @click="emit('fechar', destaque.id)"
      >
        <span class="i-lucide-x size-4" aria-hidden="true" />
      </button>
    </div>
  </section>
</template>
