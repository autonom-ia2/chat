<script>
import { mapGetters } from 'vuex';
import { useAlert } from 'dashboard/composables';
import SettingsFieldSection from 'dashboard/components-next/Settings/SettingsFieldSection.vue';
import { useVuelidate } from '@vuelidate/core';
import { required, minLength, integer } from '@vuelidate/validators';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import SingleSelectDropdown from './components/SingleSelectDropdown.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import PedirAjudaAEquipe from './canais/conectar/PedirAjudaAEquipe.vue';
import { criarManterDigitado } from 'dashboard/helper/manterDigitado';

export default {
  components: {
    SettingsFieldSection,
    Checkbox,
    ChoiceSelect,
    SingleSelectDropdown,
    NextButton,
    PedirAjudaAEquipe,
  },
  props: {
    inbox: {
      type: Object,
      default: () => ({}),
    },
  },
  setup() {
    return { v$: useVuelidate(), manterDigitado: criarManterDigitado() };
  },
  data() {
    return {
      isSMTPEnabled: false,
      address: '',
      port: '',
      login: '',
      password: '',
      domain: '',
      ssl: false,
      starttls: true,
      openSSLVerifyMode: 'none',
      authMechanism: 'login',
      // #3715: o e-mail recusou a senha ao salvar; o aviso fica embaixo do campo, até a pessoa digitar.
      erroDaSenha: '',
      // #3715: salva a senha de envio com respostas paradas, a linha do próximo passo fica fixa (o aviso some sozinho).
      envioSalvo: false,
      // #3669: a escolha de criptografia usa o ChoiceSelect do produto, não o rádio cru.
      encryptionProtocols: [
        { value: 'ssl', label: 'SSL/TLS' },
        { value: 'starttls', label: 'STARTTLS' },
      ],
      openSSLVerifyModes: [
        { key: 1, value: 'none' },
        { key: 2, value: 'peer' },
        { key: 3, value: 'client_once' },
        { key: 4, value: 'fail_if_no_peer_cert' },
      ],
      authMechanisms: [
        { key: 1, value: 'plain' },
        { key: 2, value: 'login' },
        { key: 3, value: 'cram-md5' },
        { key: 4, value: 'xoauth' },
        { key: 5, value: 'xoauth2' },
        { key: 6, value: 'ntlm' },
        { key: 7, value: 'gssapi' },
      ],
    };
  },
  validations: {
    address: { required },
    port: {
      required,
      integer,
      minLength: minLength(2),
    },
    login: { required },
    password: { required },
    domain: { required },
  },
  computed: {
    ...mapGetters({ uiFlags: 'inboxes/getUIFlags' }),
    conversasDaCaixa() {
      return {
        name: 'inbox_dashboard',
        params: {
          accountId: this.$route.params.accountId,
          inbox_id: this.inbox.id,
        },
      };
    },
  },
  watch: {
    inbox() {
      this.setDefaults();
    },
  },
  mounted() {
    this.setDefaults();
  },
  methods: {
    setDefaults() {
      const {
        smtp_enabled,
        smtp_address,
        smtp_port,
        smtp_login,
        smtp_password,
        smtp_domain,
        smtp_enable_starttls_auto,
        smtp_enable_ssl_tls,
        smtp_openssl_verify_mode,
        smtp_authentication,
      } = this.inbox;
      const doServidor = {
        isSMTPEnabled: smtp_enabled,
        address: smtp_address,
        port: smtp_port,
        login: smtp_login,
        password: smtp_password,
        domain: smtp_domain,
        starttls: smtp_enable_starttls_auto,
        ssl: smtp_enable_ssl_tls,
        openSSLVerifyMode: smtp_openssl_verify_mode,
        authMechanism: smtp_authentication,
      };
      Object.assign(this, this.manterDigitado(doServidor, this, this.inbox.id));
    },
    handleEncryptionChange(encryption) {
      if (encryption === 'ssl') {
        this.ssl = true;
        this.starttls = false;
      } else {
        this.ssl = false;
        this.starttls = true;
      }
    },
    handleSSLModeChange(mode) {
      this.openSSLVerifyMode = mode;
    },
    handleAuthMechanismChange(mode) {
      this.authMechanism = mode;
    },
    async updateInbox() {
      try {
        const payload = {
          id: this.inbox.id,
          channel: {
            smtp_enabled: this.isSMTPEnabled,
            smtp_address: this.address,
            smtp_port: this.port,
            smtp_login: this.login,
            smtp_password: this.password,
            smtp_domain: this.domain,
            smtp_enable_ssl_tls: this.ssl,
            smtp_enable_starttls_auto: this.starttls,
            smtp_openssl_verify_mode: this.openSSLVerifyMode,
            smtp_authentication: this.authMechanism,
          },
        };
        // As respostas que não saíram pela senha recusada esperam o Enviar de novo na conversa.
        // Desligar o envio não conserta a senha: a linha de reenviar é só para quem salvou o envio ligado.
        const naoSaia =
          this.isSMTPEnabled &&
          this.inbox.email_motivo_da_queda === 'envio_recusado';
        this.erroDaSenha = '';
        this.envioSalvo = false;
        await this.$store.dispatch('inboxes/updateInboxSMTP', payload);
        if (naoSaia) this.envioSalvo = true;
        // Com as respostas paradas, o aviso só confirma; o próximo passo fica na linha fixa, sem repetir.
        useAlert(
          naoSaia
            ? this.$t('INBOX_MGMT.SMTP.EDIT.SUCCESS_ENVIO_CURTO')
            : this.$t('INBOX_MGMT.SMTP.EDIT.SUCCESS_MESSAGE')
        );
      } catch (error) {
        if (error.codigo === 'saida_senha') {
          this.erroDaSenha = this.$t('INBOX_MGMT.SMTP.PASSWORD.RECUSADA');
          // O cursor volta ao campo: o próximo passo é digitar a senha certa.
          this.$nextTick(() =>
            this.$refs.campoDaSenha?.$el?.querySelector('input')?.focus()
          );
          return;
        }
        useAlert(
          error.message || this.$t('INBOX_MGMT.SMTP.EDIT.ERROR_MESSAGE')
        );
      }
    },
  },
};
</script>

<template>
  <SettingsFieldSection
    :label="$t('INBOX_MGMT.SMTP.TITLE')"
    :help-text="$t('INBOX_MGMT.SMTP.SUBTITLE')"
    class="[&>div]:!items-start [&>div>label]:mt-1 mb-4"
  >
    <form @submit.prevent="updateInbox">
      <label
        class="flex items-center gap-3 cursor-pointer min-h-11 w-fit text-body-main text-n-slate-12"
      >
        <Checkbox v-model="isSMTPEnabled" />
        {{ $t('INBOX_MGMT.SMTP.TOGGLE_AVAILABILITY') }}
      </label>
      <p>{{ $t('INBOX_MGMT.SMTP.TOGGLE_HELP') }}</p>
      <div v-if="isSMTPEnabled" class="mb-6">
        <woot-input
          v-model="address"
          :class="{ error: v$.address.$error }"
          class="w-full"
          :label="$t('INBOX_MGMT.SMTP.ADDRESS.LABEL')"
          :placeholder="$t('INBOX_MGMT.SMTP.ADDRESS.PLACE_HOLDER')"
          @blur="v$.address.$touch"
        />
        <woot-input
          v-model="port"
          type="text"
          inputmode="numeric"
          :class="{ error: v$.port.$error }"
          class="w-full"
          :label="$t('INBOX_MGMT.SMTP.PORT.LABEL')"
          :placeholder="$t('INBOX_MGMT.SMTP.PORT.PLACE_HOLDER')"
          @blur="v$.port.$touch"
        />
        <woot-input
          v-model="login"
          :class="{ error: v$.login.$error }"
          class="w-full"
          :label="$t('INBOX_MGMT.SMTP.LOGIN.LABEL')"
          :placeholder="$t('INBOX_MGMT.SMTP.LOGIN.PLACE_HOLDER')"
          @blur="v$.login.$touch"
        />
        <woot-input
          ref="campoDaSenha"
          v-model="password"
          data-campo-do-aviso="senha_de_envio"
          :class="{ error: v$.password.$error || erroDaSenha }"
          class="w-full"
          :label="$t('INBOX_MGMT.SMTP.PASSWORD.LABEL_ENVIO')"
          :placeholder="$t('INBOX_MGMT.SMTP.PASSWORD.PLACE_HOLDER')"
          type="password"
          @blur="v$.password.$touch"
          @input="erroDaSenha = ''"
        />
        <!-- #3715: a senha recusada é anunciada e traz o pedido ao suporte pronto, sem beco sem saída. -->
        <div v-if="erroDaSenha" class="flex flex-col items-start mb-3 -mt-2">
          <p data-erro-da-senha role="alert" class="m-0 text-sm text-n-ruby-11">
            {{ erroDaSenha }}
          </p>
          <PedirAjudaAEquipe
            discreto
            class="-mx-1"
            prefixo="CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE"
            motivo="EMAIL_ENVIO_SENHA"
            :caixa="inbox"
          />
        </div>
        <woot-input
          v-model="domain"
          :class="{ error: v$.domain.$error }"
          class="w-full"
          :label="$t('INBOX_MGMT.SMTP.DOMAIN.LABEL')"
          :placeholder="$t('INBOX_MGMT.SMTP.DOMAIN.PLACE_HOLDER')"
          @blur="v$.domain.$touch"
        />
        <label>{{ $t('INBOX_MGMT.SMTP.ENCRYPTION') }}</label>
        <ChoiceSelect
          :model-value="ssl ? 'ssl' : 'starttls'"
          :options="encryptionProtocols"
          :aria-label="$t('INBOX_MGMT.SMTP.ENCRYPTION')"
          class="w-full mb-4"
          @update:model-value="handleEncryptionChange"
        />
        <SingleSelectDropdown
          class="w-full"
          :label="$t('INBOX_MGMT.SMTP.OPEN_SSL_VERIFY_MODE')"
          :selected="openSSLVerifyMode"
          :options="openSSLVerifyModes"
          :action="handleSSLModeChange"
        />
        <SingleSelectDropdown
          class="w-full"
          :label="$t('INBOX_MGMT.SMTP.AUTH_MECHANISM')"
          :selected="authMechanism"
          :options="authMechanisms"
          :action="handleAuthMechanismChange"
        />
      </div>
      <NextButton
        type="submit"
        :label="$t('INBOX_MGMT.SMTP.UPDATE')"
        :is-loading="uiFlags.isUpdatingSMTP"
        :disabled="(v$.$invalid && isSMTPEnabled) || uiFlags.isUpdatingSMTP"
      />
      <!-- A área de status existe sempre, para o leitor de tela anunciar quando a linha aparece. -->
      <div role="status" class="flex flex-col items-start gap-1 mt-3">
        <template v-if="envioSalvo">
          <p data-envio-salvo class="m-0 text-sm text-n-teal-11">
            {{ $t('INBOX_MGMT.SMTP.EDIT.SUCCESS_ENVIO') }}
          </p>
          <router-link
            :to="conversasDaCaixa"
            data-ver-conversas
            class="inline-flex items-center text-sm font-medium underline min-h-11 text-n-teal-11"
          >
            {{ $t('INBOX_MGMT.SMTP.EDIT.VER_CONVERSAS') }}
          </router-link>
        </template>
      </div>
    </form>
  </SettingsFieldSection>
</template>
