<script>
import { isEmptyObject } from '../../../../helper/commons';
import { mapGetters } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useIntegrationHook } from 'dashboard/composables/useIntegrationHook';
import NewHook from './NewHook.vue';
import SingleIntegrationHooks from './SingleIntegrationHooks.vue';
import ChaveDaIaDaConta from './ChaveDaIaDaConta.vue';
import MultipleIntegrationHooks from './MultipleIntegrationHooks.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { CRM_AI_INTEGRATION_ID } from 'dashboard/helper/crmAiKey';
import { voltarDaChave } from './voltarDaChave';

export default {
  components: {
    NewHook,
    SingleIntegrationHooks,
    MultipleIntegrationHooks,
    ChaveDaIaDaConta,
    SettingsLayout,
    BaseSettingsHeader,
    NextButton,
  },
  props: {
    integrationId: {
      type: [String, Number],
      required: true,
    },
  },
  setup(props) {
    const { integrationId } = props;

    const {
      integration,
      isIntegrationMultiple,
      isIntegrationSingle,
      isHookTypeInbox,
    } = useIntegrationHook(integrationId);

    return {
      integration,
      isIntegrationMultiple,
      isIntegrationSingle,
      isHookTypeInbox,
    };
  },
  data() {
    return {
      loading: {},
      showAddHookModal: false,
      showDeleteConfirmationPopup: false,
      selectedHook: {},
      alertMessage: '',
      // #3530: a leitura das integrações já terminou (com ou sem dado).
      carregou: false,
    };
  },
  computed: {
    ...mapGetters({ uiFlags: 'integrations/getUIFlags' }),
    showIntegrationHooks() {
      return !this.uiFlags.isFetching && !isEmptyObject(this.integration);
    },
    showAddButton() {
      return this.showIntegrationHooks && this.isIntegrationMultiple;
    },
    // #3508: a chave da OpenAI da conta se cola (e se troca) na própria página, sem modal,
    // ao lado do passo a passo. ChaveDaIaDaConta decide quando o passo a passo aparece.
    isCrmAiKey() {
      return (
        this.integrationId === CRM_AI_INTEGRATION_ID &&
        this.showIntegrationHooks
      );
    },
    // A leitura terminou e esta integração não veio. A store engole o erro: lista vazia é leitura que falhou (tentar
    // de novo resolve); lista com outras integrações e sem esta é integração que não existe aqui (só voltar resolve).
    semAIntegracao() {
      return (
        this.carregou &&
        !this.uiFlags.isFetching &&
        isEmptyObject(this.integration)
      );
    },
    // #3530: quem chega à chave vindo de outra tela (as ligações do agente, a conversa, a página Ligações) tem um só
    // caminho, "Salvar e voltar". O cartão da integração embaixo, com o próprio "Conectar", fica de fora, e o
    // "‹ Integrações" do cabeçalho também: a faixa de cima já leva de volta (com ou sem salvar).
    veioDeOutraTela() {
      return (
        this.isCrmAiKey &&
        Boolean(
          voltarDaChave(this.$route.query.voltar, this.$route.params.accountId)
        )
      );
    },
    naoCarregou() {
      return (
        this.semAIntegracao &&
        !(this.$store.getters['integrations/getAppIntegrations'] || []).length
      );
    },
    deleteTitle() {
      return this.isHookTypeInbox
        ? this.$t('INTEGRATION_APPS.DELETE.TITLE.INBOX')
        : this.$t('INTEGRATION_APPS.DELETE.TITLE.ACCOUNT');
    },
    deleteMessage() {
      return this.isHookTypeInbox
        ? this.$t('INTEGRATION_APPS.DELETE.MESSAGE.INBOX')
        : this.$t('INTEGRATION_APPS.DELETE.MESSAGE.ACCOUNT');
    },
    confirmText() {
      return this.isHookTypeInbox
        ? this.$t('INTEGRATION_APPS.DELETE.CONFIRM_BUTTON_TEXT.INBOX')
        : this.$t('INTEGRATION_APPS.DELETE.CONFIRM_BUTTON_TEXT.ACCOUNT');
    },
    cancelText() {
      return this.$t('INTEGRATION_APPS.DELETE.CANCEL_BUTTON_TEXT');
    },
  },
  mounted() {
    this.carregar();
  },
  methods: {
    async carregar() {
      await this.$store.dispatch('integrations/get');
      this.carregou = true;
    },
    // A volta da página da chave depois de salvar fica com ChaveDaIaDaConta (voltarDaChave); aqui, só o "Voltar" do
    // aviso de erro, para o mesmo lugar.
    voltar() {
      const destino = voltarDaChave(
        this.$route.query.voltar,
        this.$route.params.accountId
      );
      this.$router.push(destino?.rota || { name: 'settings_applications' });
    },
    openAddHookModal() {
      if (this.isCrmAiKey) {
        this.$refs.chaveDaIa?.focar();
        return;
      }
      this.showAddHookModal = true;
    },
    hideAddHookModal() {
      this.showAddHookModal = false;
    },
    openDeletePopup(response) {
      this.showDeleteConfirmationPopup = true;
      this.selectedHook = response;
    },
    closeDeletePopup() {
      this.showDeleteConfirmationPopup = false;
    },
    async confirmDeletion() {
      try {
        await this.$store.dispatch('integrations/deleteHook', {
          hookId: this.selectedHook.id,
          appId: this.selectedHook.app_id,
        });
        this.alertMessage = this.$t(
          'INTEGRATION_APPS.DELETE.API.SUCCESS_MESSAGE'
        );
        this.closeDeletePopup();
      } catch (error) {
        const errorMessage = error?.response?.data?.message;
        this.alertMessage =
          errorMessage || this.$t('INTEGRATION_APPS.DELETE.API.ERROR_MESSAGE');
      } finally {
        useAlert(this.alertMessage);
      }
    },
  },
};
</script>

<template>
  <SettingsLayout :is-loading="uiFlags.isFetching">
    <template v-if="isIntegrationSingle" #header>
      <BaseSettingsHeader
        :title="integration.name || ''"
        description=""
        :feature-name="integrationId"
        :back-button-label="
          veioDeOutraTela ? '' : $t('INTEGRATION_SETTINGS.HEADER')
        "
      />
    </template>
    <template #body>
      <div
        v-if="semAIntegracao"
        class="flex flex-col items-start gap-3 w-full p-4 rounded-xl border border-n-ruby-6 bg-n-ruby-2"
        role="alert"
        data-integracao-nao-carregou
      >
        <p class="m-0 text-sm text-n-slate-12">
          {{
            $t(
              naoCarregou
                ? 'INTEGRATION_APPS.NAO_CARREGOU.TEXTO'
                : 'INTEGRATION_APPS.NAO_CARREGOU.NAO_EXISTE'
            )
          }}
        </p>
        <div class="flex flex-wrap gap-2">
          <NextButton
            v-if="naoCarregou"
            :label="$t('INTEGRATION_APPS.NAO_CARREGOU.TENTAR_DE_NOVO')"
            icon="i-lucide-refresh-cw"
            @click="carregar"
          />
          <NextButton
            :label="$t('INTEGRATION_APPS.NAO_CARREGOU.VOLTAR')"
            slate
            faded
            @click="voltar"
          />
        </div>
      </div>
      <div v-else-if="showIntegrationHooks" class="w-full">
        <div v-if="isIntegrationMultiple">
          <MultipleIntegrationHooks
            :integration-id="integrationId"
            :show-add-button="showAddButton"
            @add="openAddHookModal"
            @delete="openDeletePopup"
          />
        </div>

        <ChaveDaIaDaConta v-if="isCrmAiKey" ref="chaveDaIa" class="mb-4" />

        <div v-if="isIntegrationSingle && !veioDeOutraTela">
          <SingleIntegrationHooks
            :integration-id="integrationId"
            @add="openAddHookModal"
            @delete="openDeletePopup"
          />
        </div>
      </div>
    </template>
    <woot-modal v-model:show="showAddHookModal" :on-close="hideAddHookModal">
      <NewHook :integration-id="integrationId" @close="hideAddHookModal" />
    </woot-modal>

    <woot-delete-modal
      v-model:show="showDeleteConfirmationPopup"
      :on-close="closeDeletePopup"
      :on-confirm="confirmDeletion"
      :title="deleteTitle"
      :message="deleteMessage"
      :confirm-text="confirmText"
      :reject-text="cancelText"
    />
  </SettingsLayout>
</template>
