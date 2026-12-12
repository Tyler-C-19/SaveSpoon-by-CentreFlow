const jwt = require('jsonwebtoken');

const TOKEN_LIFETIME = '7d';

function signToken(userId, { lifetime = TOKEN_LIFETIME } = {}) {
  return jwt.sign({}, process.env.JWT_SECRET, {
    subject: String(userId),
    expiresIn: lifetime,
    algorithm: 'HS256',
  });
}

function verifyToken(token) {
  return jwt.verify(token, process.env.JWT_SECRET, { algorithms: ['HS256'] });
}

module.exports = { signToken, verifyToken };
