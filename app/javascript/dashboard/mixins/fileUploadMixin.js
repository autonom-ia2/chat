import { mapGetters } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { checkFileSizeLimit } from 'shared/helpers/FileHelper';
import { getMaxUploadSizeByChannel } from '@chatwoot/utils';
import { DirectUpload } from 'activestorage';
import { setDirectUploadAuthHeaders } from 'dashboard/helper/directUploadsHelper';
import {
  DEFAULT_MAXIMUM_FILE_UPLOAD_SIZE,
  resolveMaximumFileUploadSize,
} from 'shared/helpers/FileHelper';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

export default {
  computed: {
    ...mapGetters({
      accountId: 'getCurrentAccountId',
    }),
    installationLimit() {
      return resolveMaximumFileUploadSize(
        this.globalConfig.maximumFileUploadSize
      );
    },
  },

  methods: {
    maxSizeFor(
      mime,
      { inbox = this.inbox, privada = this.isOnPrivateNote } = {}
    ) {
      // Use default/installation limit for private notes
      if (privada) {
        return this.installationLimit;
      }

      const channelType = inbox?.channel_type;

      if (!channelType || channelType === INBOX_TYPES.WEB) {
        return this.installationLimit;
      }

      const channelLimit = getMaxUploadSizeByChannel({
        channelType,
        medium: inbox?.medium, // e.g. 'sms' | 'whatsapp'
        mime, // e.g. 'image/png'
      });

      if (channelLimit === DEFAULT_MAXIMUM_FILE_UPLOAD_SIZE) {
        return this.installationLimit;
      }

      return Math.min(channelLimit, this.installationLimit);
    },
    alertOverLimit(maxSizeMB) {
      useAlert(
        this.$t('CONVERSATION.FILE_SIZE_LIMIT', {
          MAXIMUM_SUPPORTED_FILE_UPLOAD_SIZE: maxSizeMB,
        })
      );
    },
    onFileUpload(file) {
      if (this.globalConfig.directUploadsEnabled) {
        this.onDirectFileUpload(file);
      } else {
        this.onIndirectFileUpload(file);
      }
    },

    onDirectFileUpload(file) {
      if (!file) return;

      const { voz } = file;
      const mime = file.file?.type || file.type;
      const maxSizeMB = this.maxSizeFor(mime, voz?.destino?.limite);

      if (!checkFileSizeLimit(file, maxSizeMB)) {
        // #3328: a janela de marcar mostra o motivo nela mesma.
        if (file.troca) file.troca.falhar({ limite: maxSizeMB });
        else this.alertOverLimit(maxSizeMB);
        if (voz) this.pararVoz(voz);
        return;
      }

      // #3356: a conversa (e o modo) de agora, não os de quando a subida terminar. A gravação
      // da seta (#3367) já traz a conversa dela.
      const { visita, effectiveReplyMode: modo } = this;
      const conversaId = voz?.destino?.conversationId ?? this.currentChat.id;
      const upload = new DirectUpload(
        file.file,
        `/api/v1/accounts/${this.accountId}/conversations/${conversaId}/direct_uploads`,
        {
          directUploadWillCreateBlobWithXHR: xhr => {
            setDirectUploadAuthHeaders(xhr);
          },
          directUploadWillStoreFileWithXHR: xhr => {
            if (file.troca) {
              xhr.upload.addEventListener('progress', file.troca.andou);
            }
          },
        }
      );

      upload.create((error, blob) => {
        if (error && file.troca) {
          file.troca.falhar();
        } else if (error && voz?.destino && !this.vozAindaAqui(voz)) {
          this.vozNaoSaiu(voz);
        } else if (error) {
          useAlert(error);
          if (voz) this.pararVoz(voz);
        } else {
          this.attachFile({ file, blob, visita, conversaId, modo });
        }
      });
    },

    onIndirectFileUpload(file) {
      if (!file) return;

      const { voz } = file;
      const mime = file.file?.type || file.type;
      const maxSizeMB = this.maxSizeFor(mime, voz?.destino?.limite);

      if (!checkFileSizeLimit(file, maxSizeMB)) {
        // #3328: a janela de marcar mostra o motivo nela mesma.
        if (file.troca) file.troca.falhar({ limite: maxSizeMB });
        else this.alertOverLimit(maxSizeMB);
        if (voz) this.pararVoz(voz);
        return;
      }

      this.attachFile({ file });
    },
  },
};
