<script setup>
import OAuthChannel from './OAuthChannel.vue';

defineOptions({
  name: 'MicrosoftOAuthChannel',
});
</script>

<template>
  <OAuthChannel
    provider="microsoft"
    :title="$t('INBOX_MGMT.ADD.MICROSOFT.TITLE')"
    :description="$t('INBOX_MGMT.ADD.MICROSOFT.DESCRIPTION')"
    :submit-button-text="$t('INBOX_MGMT.OAUTH_CREDENTIALS.SIGN_IN_MICROSOFT')"
    :error-message="$t('INBOX_MGMT.ADD.MICROSOFT.ERROR_MESSAGE')"
  />
</template>
