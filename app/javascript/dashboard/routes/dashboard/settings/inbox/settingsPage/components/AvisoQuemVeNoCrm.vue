<script setup>
import { computed } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useCrmPermissions } from 'dashboard/routes/dashboard/crm/composables/useCrmPermissions';

// #1149 (R16) — aqui se escolhe quem atende a caixa. Quem vê o quê no CRM
// (funis, cards e conversas) fica num lugar só: CRM → Caixas no CRM. O aviso
// só aparece com o CRM e a tela nova ligados na conta.
const props = defineProps({
  inboxId: { type: [Number, String], required: true },
  // #3669 — na parte "Quem atende" do canal conectado, o texto fala de canal e de funis, a língua da tela nova.
  doCanal: { type: Boolean, default: false },
});

const store = useStore();
// A tela de destino é de administrador ou crm_admin: quem só gerencia caixas lê
// o aviso, sem o link que não abriria.
const { canAdminCrm } = useCrmPermissions();
const { t } = useI18n();
// O nome da tela de caixas sai de uma chave só (o título dela).
const lugar = computed(() => t('CRM_CAIXAS.LISTA.TITULO'));
const textoDoLink = computed(() => {
  const texto = t('CRM_CAIXAS.AVISO_AGENTES.LINK', { lugar: lugar.value });
  const espaco = texto.lastIndexOf(' ');
  return {
    inicio: texto.slice(0, Math.max(espaco, 0)),
    fim: texto.slice(espaco + 1),
  };
});
const accountId = computed(() => store.getters.getCurrentAccountId);
const ligado = computed(
  () =>
    window.globalConfig?.CRM_KANBAN_ENABLED === 'true' &&
    store.getters['accounts/getAccount']?.(accountId.value)?.features?.[
      FEATURE_FLAGS.CRM_CONFIGURAR_CAIXAS
    ] === true
);
const destino = computed(() => ({
  name: 'crm_caixa',
  params: { accountId: accountId.value, inboxId: props.inboxId },
}));
</script>

<template>
  <div>
    <!-- #3669 — no canal conectado, o aviso é uma linha no fim da lista de pessoas: não pesa como a lista. -->
    <p
      v-if="ligado && doCanal"
      data-aviso-quem-ve
      data-linha-dos-funis
      class="flex flex-wrap items-center m-0 text-sm gap-x-1 text-n-slate-11"
    >
      <template v-if="canAdminCrm">
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.PESSOAS.CRM.LINHA') }}
        <router-link
          :to="destino"
          class="inline-flex items-center font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        >
          <span>
            {{ textoDoLink.inicio }}
            <span class="whitespace-nowrap">
              {{ textoDoLink.fim }}
              <span
                class="inline-block align-middle i-lucide-arrow-right size-4 ms-1 rtl:rotate-180"
                aria-hidden="true"
              />
            </span>
          </span>
        </router-link>
      </template>
      <template v-else>
        {{
          $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.PESSOAS.CRM.SEM_LINK', {
            lugar,
          })
        }}
      </template>
    </p>
    <aside
      v-else-if="ligado"
      data-aviso-quem-ve
      class="mb-6 flex items-start gap-3 rounded-2xl border border-n-blue-6 bg-n-blue-2 p-4"
    >
      <span
        class="i-lucide-eye mt-0.5 size-5 shrink-0 text-n-blue-11"
        aria-hidden="true"
      />
      <div class="flex min-w-0 flex-col gap-1">
        <p class="mb-0 text-sm font-medium text-n-slate-12">
          {{ $t('CRM_CAIXAS.AVISO_AGENTES.TITULO') }}
        </p>
        <p class="mb-0 text-sm text-n-slate-11">
          {{ $t('CRM_CAIXAS.AVISO_AGENTES.TEXTO', { lugar }) }}
        </p>
        <router-link
          v-if="canAdminCrm"
          :to="destino"
          class="inline-flex min-h-11 w-fit items-center text-sm font-medium text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        >
          <!-- A seta fica grudada na última palavra: quando o texto quebra, ela não cai sozinha na linha de baixo. -->
          <span>
            {{ textoDoLink.inicio }}
            <span class="whitespace-nowrap">
              {{ textoDoLink.fim }}
              <span
                class="inline-block align-middle i-lucide-arrow-right size-4 ms-1 rtl:rotate-180"
                aria-hidden="true"
              />
            </span>
          </span>
        </router-link>
      </div>
    </aside>
  </div>
</template>
