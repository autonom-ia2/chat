<script>
import { defineComponent, h } from 'vue';
// #3911: a porta escolhe a jornada nova do Facebook (flag conectar_facebook_novo) ou a tela de sempre.
import Facebook from './canais/conectar/meta/FacebookPorta.vue';
// #3910: a porta escolhe a jornada nova do chat do site (flag conectar_site_novo) ou o formulário de sempre.
import Website from './canais/conectar/site/ConectarSitePorta.vue';
import Twitter from './channels/Twitter.vue';
import Api from './channels/Api.vue';
// #3793 PR 5: a porta escolhe a jornada nova do e-mail (flag conectar_email_novo) ou a escolha de sempre.
import Email from './canais/conectar/email/ConectarEmailPorta.vue';
import Sms from './channels/Sms.vue';
// #3651 PR 2: a porta escolhe a jornada nova do WhatsApp oficial (flag conectar_whatsapp_oficial_novo) ou as telas de sempre.
import Whatsapp from './canais/conectar/WhatsappOficialPorta.vue';
// #3651: a porta escolhe a jornada nova de conectar (flag conectar_whatsapp_novo) ou o formulário de sempre.
import WhatsappApi from './canais/conectar/WhatsappDoCelularPorta.vue';
import WhatsappCall from './channels/WhatsappCall.vue';
import Line from './channels/Line.vue';
import Telegram from './channels/Telegram.vue';
// #3911: a porta escolhe a jornada nova do Instagram (flag conectar_meta_novo) ou a tela de sempre.
import Instagram from './canais/conectar/meta/InstagramPorta.vue';
import Tiktok from './channels/Tiktok.vue';
import Voice from './channels/Voice.vue';

const channelViewList = {
  facebook: Facebook,
  website: Website,
  twitter: Twitter,
  api: Api,
  email: Email,
  sms: Sms,
  whatsapp: Whatsapp,
  whatsapp_api: WhatsappApi,
  whatsapp_call: WhatsappCall,
  line: Line,
  telegram: Telegram,
  instagram: Instagram,
  tiktok: Tiktok,
  voice: Voice,
};

export default defineComponent({
  name: 'NewChannelView',
  props: {
    channelName: {
      type: String,
      required: true,
    },
  },
  render() {
    const ChannelComponent = channelViewList[this.channelName];
    return ChannelComponent ? h(ChannelComponent) : null;
  },
});
</script>
