Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  :code, :content, :instructions, :input, :payload, :endpoint, :draft, :answer, :reason,
  /\Anumber\z/, /\Atext\z/, /\Adescription\z/
]
