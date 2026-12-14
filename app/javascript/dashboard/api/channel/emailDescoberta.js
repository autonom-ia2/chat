/* global axios */
import ApiClient from '../ApiClient';

// #3793: onde fica o e-mail (Google, Microsoft, um provedor com senha), descoberto pelo endereço.
class EmailDescobertaAPI extends ApiClient {
  constructor() {
    super('email_descoberta', { accountScoped: true });
  }

  descobrir(email) {
    return axios.get(this.url, { params: { email } });
  }
}

export default new EmailDescobertaAPI();
