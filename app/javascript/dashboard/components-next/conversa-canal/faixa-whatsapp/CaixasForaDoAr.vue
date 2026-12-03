<script setup>
// #3326 — na lista geral de conversas, uma faixa curta por caixa com o WhatsApp desconectado. Com três ou mais, uma faixa
// só, que abre a lista ali mesmo.
import { computed, ref } from 'vue';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { useWhatsappCaido } from './useWhatsappCaido';

const MAXIMO_SEM_RESUMO = 2;

const { t } = useI18n();
const router = useRouter();
const idDaConta = useMapGetter('getCurrentAccountId');
const { quedas } = useWhatsappCaido();

const aberta = ref(false);
const resume = computed(() => quedas.value.length > MAXIMO_SEM_RESUMO);

const ver = caixa =>
  router.push({
    name: 'inbox_dashboard',
    params: { accountId: idDaConta.value, inbox_id: caixa.id },
  });
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div
    v-if="quedas.length"
    class="flex flex-col gap-2 px-3 pb-2"
    data-faixa="caixas-fora"
  >
    <Banner v-if="resume" color="ruby">
      <p class="mb-0 font-medium text-n-slate-12">
        {{
          t('CONVERSA_CANAL.WHATSAPP_CAIU.LISTA.VARIAS', { n: quedas.length })
        }}
      </p>
      <template #actions>
        <Button
          :label="
            aberta
              ? t('CONVERSA_CANAL.WHATSAPP_CAIU.LISTA.MOSTRAR_MENOS')
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.LISTA.VER_QUAIS')
          "
          class="min-h-11"
          :aria-expanded="aberta"
          @click="aberta = !aberta"
        />
      </template>
    </Banner>
    <div
      v-if="!resume || aberta"
      class="flex flex-col gap-2 overflow-y-auto max-h-60"
    >
      <Banner v-for="caixa in quedas" :key="caixa.id" color="ruby">
        <p class="mb-0 font-medium text-n-slate-12">{{ caixa.name }}</p>
        <p class="mb-0 text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO') }}
        </p>
        <template #actions>
          <Button
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.LISTA.VER')"
            class="min-h-11"
            :aria-label="
              t('CONVERSA_CANAL.WHATSAPP_CAIU.LISTA.VER_A_CAIXA', {
                caixa: caixa.name,
              })
            "
            @click="ver(caixa)"
          />
        </template>
      </Banner>
    </div>
  </div>
</template>
